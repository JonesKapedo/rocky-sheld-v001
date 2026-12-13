import os
import re
import sqlite3
import threading
import subprocess
import hashlib
import secrets
import json
import psutil
from flask import Flask, render_template, request, redirect, url_for, session, jsonify
from flask_socketio import SocketIO, emit

app = Flask(__name__)
app.secret_key = os.environ.get('SESSION_SECRET', secrets.token_hex(32))
app.config['SESSION_COOKIE_HTTPONLY'] = True
app.config['SESSION_COOKIE_SAMESITE'] = 'Lax'
if os.environ.get('ROCKY_SHIELD_HTTPS', '').strip().lower() in ('1', 'true', 'yes'):
    app.config['SESSION_COOKIE_SECURE'] = True
socketio = SocketIO(app, cors_allowed_origins='*', async_mode='threading')

DB_PATH = os.path.join(os.path.dirname(__file__), 'shield.db')

# Path to the main scanner script (one level up from dashboard/)
SHIELD_SCRIPT = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    'rockyshield.sh'
)

ANSI_ESCAPE = re.compile(r'\x1B(?:[@-Z\\-_]|\[[0-?]*[ -/]*[@-~])')

# ─────────────────────────────────────────
# DB helpers
# ─────────────────────────────────────────
def get_db():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn

def init_db():
    conn = get_db()
    conn.execute('''
        CREATE TABLE IF NOT EXISTS users (
            id INTEGER PRIMARY KEY,
            username TEXT UNIQUE NOT NULL,
            password_hash TEXT NOT NULL,
            recovery_phrase_hash TEXT,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        )
    ''')
    # Migration: add column if upgrading from older schema
    try:
        conn.execute('ALTER TABLE users ADD COLUMN recovery_phrase_hash TEXT')
    except Exception:
        pass
    conn.commit()
    conn.close()

def hash_password(pw):
    return hashlib.sha256(f'rocky_shield_v4:{pw}'.encode()).hexdigest()

def is_setup_complete():
    conn = get_db()
    n = conn.execute('SELECT COUNT(*) FROM users').fetchone()[0]
    conn.close()
    return n > 0

def check_credentials(username, password):
    conn = get_db()
    row = conn.execute(
        'SELECT id FROM users WHERE username=? AND password_hash=?',
        (username, hash_password(password))
    ).fetchone()
    conn.close()
    return row is not None

# ─────────────────────────────────────────
# Shield status helpers
# ─────────────────────────────────────────
def shield_dir():
    return os.path.expanduser('~/.rocky-shield')

def monitor_running():
    pid_file = os.path.join(shield_dir(), 'monitor.pid')
    try:
        if os.path.exists(pid_file):
            with open(pid_file) as f:
                pid = int(f.read().strip())
            os.kill(pid, 0)
            return True
    except Exception:
        pass
    return False


def is_monitor_running():
    return monitor_running()


def autokill_on():
    return os.path.exists(os.path.join(shield_dir(), 'autokill.enabled'))


def is_autokill_on():
    return autokill_on()

def read_log_tail(filename, n=15):
    path = os.path.join(shield_dir(), 'logs', filename)
    try:
        if os.path.exists(path):
            with open(path) as f:
                lines = f.readlines()
            return [l.rstrip() for l in lines[-n:] if l.strip()]
    except Exception:
        pass
    return []

def alert_count():
    try:
        path = os.path.join(shield_dir(), 'logs', 'alerts.log')
        if os.path.exists(path):
            with open(path) as f:
                return sum(1 for l in f if '[ALERT]' in l)
    except Exception:
        pass
    return 0

def kill_count():
    try:
        path = os.path.join(shield_dir(), 'logs', 'kills.log')
        if os.path.exists(path):
            with open(path) as f:
                return len(f.readlines())
    except Exception:
        pass
    return 0

# ─────────────────────────────────────────
# NEW: System Metrics (v4.0)
# ─────────────────────────────────────────
def get_system_metrics():
    """Get real-time system resource metrics"""
    try:
        net = psutil.net_io_counters()
        ts = None
        try:
            import datetime
            ts = datetime.datetime.now().isoformat(timespec='seconds')
        except Exception:
            pass
        return {
            'cpu_percent': psutil.cpu_percent(interval=0.2),
            'memory_percent': psutil.virtual_memory().percent,
            # compatibility keys used elsewhere
            'ram_percent': psutil.virtual_memory().percent,
            'disk_percent': psutil.disk_usage('/').percent,
            'network_sent': net.bytes_sent,
            'network_recv': net.bytes_recv,
            'network': {'in': net.bytes_recv, 'out': net.bytes_sent},
            'process_count': len(psutil.pids()),
            'timestamp': ts,
        }
    except Exception:
        return {
            'cpu_percent': 0,
            'memory_percent': 0,
            'ram_percent': 0,
            'disk_percent': 0,
            'network_sent': 0,
            'network_recv': 0,
            'network': {'in': 0, 'out': 0},
            'process_count': 0,
            'timestamp': None,
        }


def get_privilege_status():
    """Detect if the dashboard process has elevated privileges (best effort)."""
    try:
        if os.name == 'nt':
            try:
                import ctypes
                is_admin = bool(ctypes.windll.shell32.IsUserAnAdmin())
            except Exception:
                is_admin = False
            return {
                'elevated': is_admin,
                'platform': 'windows',
                'detail': 'Administrator session' if is_admin else 'Standard user — full scans/quarantine may be limited',
            }
        euid = getattr(os, 'geteuid', lambda: 0)()
        elevated = euid == 0 or os.environ.get('ROCKY_SHIELD_ADMIN') == 'true'
        return {
            'elevated': elevated,
            'platform': 'posix',
            'detail': 'Running as root (full system access)' if elevated else 'Running as non-root — some checks require sudo/root',
        }
    except Exception:
        return {'elevated': False, 'platform': 'unknown', 'detail': 'Could not determine privilege level'}


def get_system_profile():
    """Best-effort local system profile for the profile page."""
    try:
        import platform
        import datetime
        uname = platform.uname()
        hostname = uname.node or 'unknown'
        try:
            os_release = ''
            if os.path.isfile('/etc/os-release'):
                with open('/etc/os-release', 'r', encoding='utf-8', errors='replace') as f:
                    for line in f:
                        if line.startswith('PRETTY_NAME='):
                            os_release = line.split('=', 1)[1].strip().strip('"')
                            break
        except Exception:
            os_release = ''
        uptime = 'unknown'
        try:
            with open('/proc/uptime', 'r', encoding='utf-8', errors='replace') as f:
                secs = float(f.read().split()[0])
                days = int(secs // 86400)
                hours = int((secs % 86400) // 3600)
                mins = int((secs % 3600) // 60)
                uptime = f'{days}d {hours}h {mins}m'
        except Exception:
            try:
                boot = psutil.boot_time()
                delta = datetime.datetime.now() - datetime.datetime.fromtimestamp(boot)
                uptime = str(delta).split('.')[0]
            except Exception:
                pass
        local_ip = '—'
        try:
            import socket
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            s.connect(('8.8.8.8', 80))
            local_ip = s.getsockname()[0]
            s.close()
        except Exception:
            try:
                import socket
                local_ip = socket.gethostbyname(socket.gethostname())
            except Exception:
                pass
        return {
            'hostname': hostname,
            'platform': platform.system(),
            'platform_detail': f'{uname.system} {uname.release}',
            'os_release': os_release,
            'architecture': uname.machine or platform.machine(),
            'processor': uname.processor or platform.processor() or 'unknown',
            'python_version': platform.python_version(),
            'uptime': uptime,
            'local_ip': local_ip,
            'route_src_ip': local_ip,
            'home': os.path.expanduser('~'),
            'shell': os.environ.get('SHELL', 'unknown'),
            'lang': os.environ.get('LANG', 'unknown'),
        }
    except Exception:
        return {
            'hostname': 'unknown', 'platform': 'unknown', 'platform_detail': 'unknown',
            'os_release': '', 'architecture': 'unknown', 'processor': 'unknown',
            'python_version': 'unknown', 'uptime': 'unknown', 'local_ip': '—',
            'route_src_ip': '—', 'home': os.path.expanduser('~'),
            'shell': os.environ.get('SHELL', 'unknown'), 'lang': os.environ.get('LANG', 'unknown'),
        }


def get_integrity_status():
    """Summarize Rocky Shield integrity baseline from ~/.rocky-shield/baseline."""
    try:
        base = shield_dir()
        bl = os.path.join(base, 'baseline')
        hf = os.path.join(bl, 'hashes.sha256')
        if not os.path.isdir(bl):
            return {
                'baseline_dir': bl,
                'has_baseline': False,
                'hash_count': 0,
                'baseline_mtime': None,
                'baseline_age_hint': 'No baseline — run a full scan to create one.',
            }
        count = 0
        if os.path.isfile(hf):
            try:
                with open(hf, 'r', encoding='utf-8', errors='replace') as f:
                    for line in f:
                        if line.strip():
                            count += 1
            except Exception:
                pass
        mtime = None
        try:
            mtime = os.path.getmtime(hf if os.path.isfile(hf) else bl)
        except Exception:
            mtime = None
        age = None
        if mtime:
            import datetime
            age = datetime.datetime.fromtimestamp(mtime).strftime('%Y-%m-%d %H:%M:%S')
        return {
            'baseline_dir': bl,
            'has_baseline': os.path.isfile(hf),
            'hash_count': count,
            'baseline_mtime': age,
            'baseline_age_hint': f'{count} recorded hashes' if count else 'Baseline file missing or empty.',
        }
    except Exception:
        return {
            'baseline_dir': os.path.join(shield_dir(), 'baseline'),
            'has_baseline': False,
            'hash_count': 0,
            'baseline_mtime': None,
            'baseline_age_hint': 'Unable to read baseline.',
        }

SYSTEM_PROCESS_HINTS = (
    'systemd', 'kthreadd', 'kworker', 'irq/', 'rcu_', 'migration/', 'watchdog', 'cpuhp',
    'dbus-daemon', 'polkitd', 'networkmanager', 'wpa_supplicant', 'udisksd', 'upowerd',
    'accounts-daemon', 'gdm', 'gdm-x-session', 'xorg', 'xwayland', 'pipewire', 'wireplumber',
    'pulseaudio', 'rtkit-daemon', 'avahi-daemon', 'bluetoothd', 'cupsd', 'colord', 'snapd',
    'containerd', 'dockerd', 'cron', 'sshd', 'systemd-journald', 'systemd-udevd',
    'systemd-logind', 'systemd-resolved', 'systemd-timesyncd', 'login', 'agetty',
)


def _classify_process(name: str, pid: int) -> tuple[str, str]:
    if pid <= 2:
        return 'system', 'core_system'
    n = (name or '').lower()
    for h in SYSTEM_PROCESS_HINTS:
        if n == h or n.startswith(h.rstrip('_/')):
            return 'system', 'system_service'
    if n.startswith('k') and ('worker' in n or n == 'kthreadd'):
        return 'system', 'kernel'
    return 'user', 'user_app'


def _threat_category(cpu: float, mem: float, name: str) -> tuple[str, str]:
    n = (name or '').lower()
    suspicious_tokens = (
        'xmrig', 'cryptominer', 'miner', 'nc ', 'netcat', 'ncat', 'socat',
        'reverse', 'meterpreter', 'cobalt', 'beacon'
    )
    if any(t in n for t in suspicious_tokens):
        if cpu >= 30 or mem >= 20:
            return 'critical', 'known_suspicious_name_plus_activity'
        return 'high', 'known_suspicious_name'
    if cpu >= 85 or mem >= 85:
        return 'critical', 'extreme_resource_usage'
    if cpu >= 50 or mem >= 60:
        return 'high', 'elevated_resource_usage'
    if cpu >= 20 or mem >= 30:
        return 'watch', 'moderate_resource_usage'
    return 'normal', 'baseline'


def get_process_list(limit=80):
    """Get list of running processes with classification and threat hints."""
    try:
        processes = []
        for proc in psutil.process_iter(['pid', 'name', 'cpu_percent', 'memory_percent', 'username']):
            try:
                info = proc.info
                name = info.get('name') or ''
                pid = int(info.get('pid') or 0)
                cpu = float(info.get('cpu_percent') or 0)
                mem = float(info.get('memory_percent') or 0)
                kind, kind_detail = _classify_process(name, pid)
                threat_level, threat_reason = _threat_category(cpu, mem, name)
                processes.append({
                    'pid': pid,
                    'name': name,
                    'cpu': cpu,
                    'memory': mem,
                    'username': info.get('username') or '',
                    'category': kind,
                    'category_detail': kind_detail,
                    'threat_level': threat_level,
                    'threat_reason': threat_reason,
                })
            except (psutil.NoSuchProcess, psutil.AccessDenied, psutil.ZombieProcess):
                continue
        processes.sort(key=lambda x: (x['threat_level'] == 'critical', x['threat_level'] == 'high', x['cpu']), reverse=True)
        return processes[:limit]
    except Exception:
        return []

def calculate_health_score():
    """Calculate system health score based on metrics"""
    try:
        metrics = get_system_metrics()
        alerts = alert_count()
        kills = kill_count()
        
        # Base score 100
        score = 100
        
        # Deduct for high CPU
        if metrics['cpu_percent'] > 80:
            score -= 15
        elif metrics['cpu_percent'] > 60:
            score -= 8
        elif metrics['cpu_percent'] > 40:
            score -= 3
        
        # Deduct for high memory
        if metrics['memory_percent'] > 90:
            score -= 15
        elif metrics['memory_percent'] > 75:
            score -= 8
        elif metrics['memory_percent'] > 60:
            score -= 3
        
        # Deduct for alerts
        score -= min(alerts * 2, 20)
        
        # Deduct for kills (recent activity)
        score -= min(kills, 10)
        
        return max(0, min(100, score))
    except Exception:
        return 95

def is_offline():
    """Check if system is offline (no internet)"""
    try:
        import socket
        socket.create_connection(("8.8.8.8", 53), timeout=2)
        return False
    except Exception:
        return True

# ─────────────────────────────────────────
# Routes
# ─────────────────────────────────────────
def _skip_auth():
    v = os.environ.get('ROCKY_SHIELD_SKIP_AUTH', '').strip().lower()
    return v in ('1', 'true', 'yes', 'on')

@app.route('/')
def index():
    if _skip_auth() and is_setup_complete():
        conn = get_db()
        row = conn.execute('SELECT username FROM users ORDER BY id ASC LIMIT 1').fetchone()
        conn.close()
        if row:
            session['user'] = row['username']
            return redirect(url_for('dashboard'))
    return redirect(url_for('splash'))

@app.route('/splash')
def splash():
    if _skip_auth() and is_setup_complete():
        conn = get_db()
        row = conn.execute('SELECT username FROM users ORDER BY id ASC LIMIT 1').fetchone()
        conn.close()
        if row:
            session['user'] = row['username']
            return redirect(url_for('dashboard'))
    return render_template('splash.html')

@app.route('/entry')
def entry():
    if _skip_auth() and is_setup_complete():
        conn = get_db()
        row = conn.execute('SELECT username FROM users ORDER BY id ASC LIMIT 1').fetchone()
        conn.close()
        if row:
            session['user'] = row['username']
            return redirect(url_for('dashboard'))
    if not is_setup_complete():
        return redirect(url_for('setup'))
    if 'user' in session:
        return redirect(url_for('dashboard'))
    return redirect(url_for('login'))

@app.route('/setup', methods=['GET', 'POST'])
def setup():
    if is_setup_complete():
        return redirect(url_for('login'))
    error = None
    if request.method == 'POST':
        username = request.form.get('username', '').strip()
        password = request.form.get('password', '')
        confirm  = request.form.get('confirm', '')
        phrase   = request.form.get('recovery_phrase', '').strip()
        if not username or not password:
            error = 'Username and password are required.'
        elif len(password) < 6:
            error = 'Password must be at least 6 characters.'
        elif password != confirm:
            error = 'Passwords do not match.'
        elif len(phrase) < 4:
            error = 'Recovery phrase must be at least 4 characters.'
        else:
            try:
                conn = get_db()
                conn.execute(
                    'INSERT INTO users (username, password_hash, recovery_phrase_hash) VALUES (?,?,?)',
                    (username, hash_password(password), hash_password(phrase))
                )
                conn.commit()
                conn.close()
                session['user'] = username
                session['csrf_token'] = secrets.token_urlsafe(32)
                return redirect(url_for('dashboard'))
            except sqlite3.IntegrityError:
                error = 'Username already taken.'
    return render_template('setup.html', error=error)

@app.route('/forgot', methods=['GET', 'POST'])
def forgot():
    if not is_setup_complete():
        return redirect(url_for('setup'))
    error = None
    success = None
    step = request.args.get('step', '1')

    if request.method == 'POST':
        username = request.form.get('username', '').strip()
        phrase   = request.form.get('recovery_phrase', '').strip()
        new_pw   = request.form.get('new_password', '')
        confirm  = request.form.get('confirm', '')

        if not username or not phrase:
            error = 'Username and recovery phrase are required.'
        else:
            conn = get_db()
            row = conn.execute(
                'SELECT id, recovery_phrase_hash FROM users WHERE username=?',
                (username,)
            ).fetchone()
            conn.close()

            if not row:
                error = 'Username not found.'
            elif row['recovery_phrase_hash'] is None:
                error = 'No recovery phrase set for this account. Delete shield.db and re-run setup.'
            elif row['recovery_phrase_hash'] != hash_password(phrase):
                error = 'Recovery phrase is incorrect.'
            elif not new_pw:
                # Phrase verified — show step 2 (set new password) via same form
                return render_template('forgot.html', error=None,
                                       verified=True,
                                       username=username,
                                       phrase=phrase)
            else:
                # Step 2: set new password
                if len(new_pw) < 6:
                    error = 'Password must be at least 6 characters.'
                    return render_template('forgot.html', error=error,
                                           verified=True,
                                           username=username, phrase=phrase)
                elif new_pw != confirm:
                    error = 'Passwords do not match.'
                    return render_template('forgot.html', error=error,
                                           verified=True,
                                           username=username, phrase=phrase)
                else:
                    conn = get_db()
                    conn.execute(
                        'UPDATE users SET password_hash=? WHERE username=?',
                        (hash_password(new_pw), username)
                    )
                    conn.commit()
                    conn.close()
                    success = 'Password updated. You can now log in.'
                    return render_template('forgot.html', success=success,
                                           verified=False)

    return render_template('forgot.html', error=error, verified=False)

@app.route('/login', methods=['GET', 'POST'])
def login():
    if not is_setup_complete():
        return redirect(url_for('setup'))
    if 'user' in session:
        return redirect(url_for('dashboard'))
    error = None
    if request.method == 'POST':
        username = request.form.get('username', '').strip()
        password = request.form.get('password', '')
        if check_credentials(username, password):
            session['user'] = username
            session['csrf_token'] = secrets.token_urlsafe(32)
            return redirect(url_for('dashboard'))
        error = 'Wrong username or password.'
    return render_template('login.html', error=error)

@app.route('/logout')
def logout():
    session.clear()
    return redirect(url_for('login'))

@app.route('/dashboard')
def dashboard():
    if 'user' not in session:
        return redirect(url_for('login'))
    priv = get_privilege_status()
    integ = get_integrity_status()
    return render_template('dashboard.html',
        page='dashboard',
        user=session['user'],
        monitor=monitor_running(),
        autokill=autokill_on(),
        alerts=read_log_tail('alerts.log', 8),
        kills=read_log_tail('kills.log', 8),
        alert_count=alert_count(),
        kill_count=kill_count(),
        offline=is_offline(),
        health_score=calculate_health_score(),
        priv=priv,
        integrity=integ,
    )

@app.route('/usage')
def usage():
    if 'user' not in session:
        return redirect(url_for('login'))
    try:
        monitor = is_monitor_running()
    except Exception:
        monitor = False
    try:
        autokill = is_autokill_on()
    except Exception:
        autokill = False
    try:
        priv = get_privilege_status()
    except Exception:
        priv = {'elevated': False}
    return render_template(
        'usage.html',
        page='usage',
        user=session['user'],
        monitor=monitor,
        autokill=autokill,
        priv=priv,
    )

@app.route('/processes')
def processes():
    if 'user' not in session:
        return redirect(url_for('login'))
    return render_template('processes.html', page='processes', user=session['user'])

@app.route('/quarantine')
def quarantine():
    if 'user' not in session:
        return redirect(url_for('login'))
    return render_template('quarantine.html', page='quarantine', user=session['user'])

@app.route('/schedule')
def schedule():
    if 'user' not in session:
        return redirect(url_for('login'))
    return render_template('schedule.html', page='schedule', user=session['user'])

@app.route('/rules')
def rules():
    if 'user' not in session:
        return redirect(url_for('login'))
    return render_template('rules.html', page='rules', user=session['user'])

@app.route('/activity')
def activity():
    if 'user' not in session:
        return redirect(url_for('login'))
    alerts = read_log_tail('alerts.log', 80)
    kills = read_log_tail('kills.log', 80)
    return render_template('activity.html', page='activity', user=session['user'], alerts=alerts, kills=kills)

@app.route('/network')
def network():
    if 'user' not in session:
        return redirect(url_for('login'))
    return render_template('network.html', page='network', user=session['user'])

@app.route('/profile')
def profile_page():
    if 'user' not in session:
        return redirect(url_for('login'))
    return render_template('profile.html',
        page='profile',
        user=session['user'],
        sysinfo=get_system_profile(),
        priv=get_privilege_status(),
    )

@app.route('/terminal')
def terminal_page():
    if 'user' not in session:
        return redirect(url_for('login'))
    return render_template('terminal.html',
        page='terminal',
        user=session['user'],
        monitor=is_monitor_running(),
        autokill=is_autokill_on(),
    )

# ─────────────────────────────────────────
# NEW: API Endpoints (v4.0)
# ─────────────────────────────────────────
@app.route('/api/metrics')
def api_metrics():
    if 'user' not in session:
        return jsonify({'error': 'Unauthorized'}), 401
    if not session.get('csrf_token'):
        session['csrf_token'] = secrets.token_urlsafe(32)
    return jsonify(get_system_metrics())

@app.route('/api/telemetry')
def api_telemetry():
    if 'user' not in session:
        return jsonify({'error': 'Unauthorized'}), 401
    m = get_system_metrics()
    return jsonify({
        'cpu': m.get('cpu_percent', 0),
        'memory': m.get('ram_percent', 0),
        'disk': m.get('disk_percent', 0),
        'network': m.get('network', {'in': 0, 'out': 0}),
        'timestamp': m.get('timestamp'),
    })


@app.route('/api/network_stats')
def api_network_stats():
    if 'user' not in session:
        return jsonify({'error': 'Unauthorized'}), 401
    try:
        net = psutil.net_io_counters()
        conns = []
        try:
            for c in psutil.net_connections(kind='inet'):
                try:
                    laddr = f'{getattr(c.laddr, "ip", "")}:{getattr(c.laddr, "port", "")}' if c.laddr else ''
                    raddr = f'{getattr(c.raddr, "ip", "")}:{getattr(c.raddr, "port", "")}' if c.raddr else ''
                    conns.append({
                        'status': str(c.status or ''),
                        'laddr': laddr,
                        'raddr': raddr,
                        'pid': c.pid,
                    })
                except Exception:
                    continue
        except psutil.AccessDenied:
            conns = []
        except Exception:
            conns = []
        suspicious_ports = {4444, 1337, 31337, 5555, 6666, 7777, 8888, 9999}
        listening = 0
        established = 0
        susp = set()
        for c in conns:
            st = (c.get('status') or '').upper()
            if st == 'LISTEN':
                listening += 1
            if st == 'ESTABLISHED':
                established += 1
            for addr in (c.get('laddr') or '', c.get('raddr') or ''):
                if ':' in addr:
                    try:
                        port = int(addr.rsplit(':', 1)[-1])
                        if port in suspicious_ports:
                            susp.add(port)
                    except Exception:
                        pass
        return jsonify({
            'ok': True,
            'bytes_sent': net.bytes_sent,
            'bytes_recv': net.bytes_recv,
            'active_connections': len(conns),
            'listening_ports': listening,
            'established': established,
            'suspicious_ports': sorted(list(susp)),
            'connections_sample': conns[:80],
        })
    except Exception as e:
        return jsonify({'ok': False, 'error': str(e)}), 500

@app.route('/api/processes')
def api_processes():
    """Get process list as JSON"""
    if 'user' not in session:
        return jsonify({'error': 'Unauthorized'}), 401
    return jsonify({'processes': get_process_list()})


@app.route('/api/process/<int:pid>')
def api_process_detail(pid):
    if 'user' not in session:
        return jsonify({'error': 'Unauthorized'}), 401
    try:
        p = psutil.Process(pid)
        with p.oneshot():
            try:
                cmdline = ' '.join(p.cmdline()) if p.cmdline() else '(not available)'
            except Exception:
                cmdline = '(not available)'
            try:
                exe = p.exe()
            except Exception:
                exe = '(not available)'
            try:
                cwd = p.cwd()
            except Exception:
                cwd = '(not available)'
            try:
                ppid = p.ppid()
            except Exception:
                ppid = None
            try:
                create_time = p.create_time()
                import datetime
                started = datetime.datetime.fromtimestamp(create_time).strftime('%Y-%m-%d %H:%M:%S')
            except Exception:
                started = '(unknown)'
            try:
                num_threads = p.num_threads()
            except Exception:
                num_threads = None
            try:
                conns = len(p.connections(kind='inet'))
            except Exception:
                conns = None
        name = p.name() if hasattr(p, 'name') else str(pid)
        cpu = 0.0
        mem = 0.0
        try:
            cpu = float(p.cpu_percent(interval=0))
            mem = float(p.memory_percent())
        except Exception:
            pass
        kind, kind_detail = _classify_process(name, pid)
        threat_level, threat_reason = _threat_category(cpu, mem, name)
        return jsonify({
            'ok': True,
            'pid': pid,
            'name': name,
            'username': None,
            'ppid': ppid,
            'exe': exe,
            'cmdline': cmdline,
            'cwd': cwd,
            'started': started,
            'num_threads': num_threads,
            'inet_connections': conns,
            'cpu_percent': cpu,
            'memory_percent': round(mem, 2),
            'category': kind,
            'category_detail': kind_detail,
            'threat_level': threat_level,
            'threat_reason': threat_reason,
        })
    except psutil.NoSuchProcess:
        return jsonify({'ok': False, 'error': 'Process no longer exists.'}), 404
    except psutil.AccessDenied:
        return jsonify({'ok': False, 'error': 'Access denied reading this process (try running Rocky Shield with elevated privileges).'}), 403
    except Exception as e:
        return jsonify({'ok': False, 'error': str(e)}), 500

@app.route('/api/health')
def api_health():
    """Get health score as JSON"""
    if 'user' not in session:
        return jsonify({'error': 'Unauthorized'}), 401
    return jsonify({'health_score': calculate_health_score()})

@app.route('/api/offline')
def api_offline():
    """Check offline status"""
    if 'user' not in session:
        return jsonify({'error': 'Unauthorized'}), 401
    return jsonify({'offline': is_offline()})

def _require_csrf():
    token = (request.headers.get('X-CSRF-Token') or '').strip()
    sess = (session.get('csrf_token') or '').strip()
    if not token or not sess or not secrets.compare_digest(token, sess):
        return jsonify({'error': 'Invalid or missing CSRF token'}), 403
    return None


@app.route('/api/kill_process/<int:pid>', methods=['POST'])
def api_kill_process(pid):
    """Kill a process by PID (guarded)"""
    if 'user' not in session:
        return jsonify({'error': 'Unauthorized'}), 401
    bad = _require_csrf()
    if bad:
        return bad
    if pid <= 1:
        return jsonify({'success': False, 'error': 'Refusing to signal PID <= 1.'}), 400
    if pid == os.getpid():
        return jsonify({'success': False, 'error': 'Refusing to kill the dashboard process.'}), 400
    try:
        import signal
        os.kill(pid, signal.SIGTERM)
        return jsonify({'success': True, 'message': f'Sent SIGTERM to PID {pid}'})
    except ProcessLookupError:
        return jsonify({'success': False, 'error': 'Process not found.'}), 404
    except PermissionError:
        return jsonify({'success': False, 'error': 'Permission denied (try running with elevated privileges).'}), 403
    except Exception as e:
        return jsonify({'success': False, 'error': str(e)}), 400

@app.route('/api/admin/elevate', methods=['POST'])
def api_admin_elevate():
    """Request admin privilege elevation"""
    if 'user' not in session:
        return jsonify({'error': 'Unauthorized'}), 401
    bad = _require_csrf()
    if bad:
        return bad
    is_snap = os.path.exists('/etc/snap-release') or os.environ.get('SNAP') is not None
    try:
        is_root = os.geteuid() == 0
    except Exception:
        is_root = False
    is_admin_env = os.environ.get('ROCKY_SHIELD_ADMIN') == 'true'
    if is_root or is_admin_env:
        return jsonify({'success': True, 'message': 'Already running with elevated privileges', 'reload': True})
    if is_snap:
        return jsonify({
            'success': False,
            'error': 'For Snap installations, restart the application with sudo: sudo rocky-shield.shield-gui',
            'needs_sudo': True
        })
    try:
        import shutil
        if shutil.which('pkexec'):
            return jsonify({
                'success': False,
                'error': 'Restart the application with elevated privileges using pkexec or sudo',
                'instruction': 'Run: pkexec python3 rocky_shield_desktop.py OR sudo python3 rocky_shield_desktop.py'
            })
        return jsonify({
            'success': False,
            'error': 'Restart the application with sudo',
            'instruction': 'Run: sudo python3 rocky_shield_desktop.py'
        })
    except Exception as e:
        return jsonify({'success': False, 'error': str(e)}), 500

# ─────────────────────────────────────────
# WebSocket — command execution
# ─────────────────────────────────────────
ALLOWED_CMDS = {
    '', 'full', 'scan', 'quick', 'pkg', 'packages', 'net', 'network',
    'proc', 'processes', 'persist', 'integrity', 'perms', 'scripts',
    'files', 'start', 'stop', 'restart', 'status', 'logs', 'quarantine',
    'help', 'autokill', 'authorize', 'revoke', 'restore',
    # NEW v4.0 commands
    'metrics', 'health', 'processes', 'kill', 'suspend', 'inspect',
    'schedule', 'export', 'import', 'rules', 'optimize', 'offline',
}

@socketio.on('run_command')
def handle_command(data):
    if 'user' not in session:
        emit('output', {'text': '[AUTH ERROR] Please log in again.', 'type': 'error'})
        return

    sid = request.sid
    raw = data.get('command', '').strip()
    if not raw or len(raw) > 2000:
        socketio.emit('output', {'text': '[ERR] Invalid command.', 'type': 'error'}, to=sid)
        return

    if re.search(r'[;&|`$<>]', raw):
        socketio.emit('output', {'text': '[ERR] Shell metacharacters are not allowed.', 'type': 'error'}, to=sid)
        return

    parts = raw.split()
    base = parts[0].lower()

    if base in ('clear', 'cls'):
        emit('output', {'text': '__CLEAR__', 'type': 'system'})
        return
    if base == 'help':
        parts = ['shield', 'help']
    elif base == 'shield':
        pass
    else:
        socketio.emit('output',
            {'text': f'[ERR] Unknown command "{base}". Try: shield help', 'type': 'error'},
            to=sid)
        return

    args = parts[1:] if parts[0].lower() == 'shield' else parts[1:]
    sub = args[0].lower() if args else ''
    if sub not in ALLOWED_CMDS:
        socketio.emit('output',
            {'text': f'[ERR] Unknown subcommand "{sub}". Type shield help.', 'type': 'error'},
            to=sid)
        return
    if sub == 'autokill' and len(args) > 1 and args[1].lower() not in ('on', 'off', 'status'):
        socketio.emit('output', {'text': '[ERR] Usage: shield autokill [on|off|status]', 'type': 'error'}, to=sid)
        return
    if sub in ('restore', 'revoke') and len(args) < 2:
        socketio.emit('output', {'text': f'[ERR] Usage: shield {sub} <name-or-id>', 'type': 'error'}, to=sid)
        return

    cmd_display = 'shield ' + ' '.join(args) if args else 'shield'
    socketio.emit('output', {'text': f'$ {cmd_display}', 'type': 'cmd'}, to=sid)

    def run():
        try:
            full_cmd = ['bash', SHIELD_SCRIPT] + (args if args else [])
            proc = subprocess.Popen(
                full_cmd,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                bufsize=1,
            )
            for line in iter(proc.stdout.readline, ''):
                clean = ANSI_ESCAPE.sub('', line).rstrip()
                if clean:
                    socketio.emit('output', {'text': clean, 'type': 'out'}, to=sid)
            proc.stdout.close()
            proc.wait()
            code = proc.returncode
            t = 'ok' if code == 0 else 'error'
            socketio.emit('output',
                {'text': f'── done (exit {code}) ──', 'type': t}, to=sid)
            socketio.emit('cmd_done', {}, to=sid)
        except Exception as e:
            socketio.emit('output', {'text': f'[ERR] {e}', 'type': 'error'}, to=sid)
            socketio.emit('cmd_done', {}, to=sid)

    t = threading.Thread(target=run, daemon=True)
    t.start()

# ─────────────────────────────────────────
# Run
# ─────────────────────────────────────────
if __name__ == '__main__':
    init_db()
    port = int(os.environ.get('PORT', 5000))
    socketio.run(app, host='0.0.0.0', port=port, debug=False, allow_unsafe_werkzeug=True)
