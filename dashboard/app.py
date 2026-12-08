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

def autokill_on():
    return os.path.exists(os.path.join(shield_dir(), 'autokill.enabled'))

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
        return {
            'cpu_percent': psutil.cpu_percent(interval=0.5),
            'memory_percent': psutil.virtual_memory().percent,
            'disk_percent': psutil.disk_usage('/').percent,
            'network_sent': psutil.net_io_counters().bytes_sent,
            'network_recv': psutil.net_io_counters().bytes_recv,
            'process_count': len(psutil.pids()),
        }
    except Exception:
        return {
            'cpu_percent': 0,
            'memory_percent': 0,
            'disk_percent': 0,
            'network_sent': 0,
            'network_recv': 0,
            'process_count': 0,
        }

def get_process_list(limit=50):
    """Get list of running processes"""
    try:
        processes = []
        for proc in psutil.process_iter(['pid', 'name', 'cpu_percent', 'memory_percent']):
            try:
                processes.append({
                    'pid': proc.info['pid'],
                    'name': proc.info['name'],
                    'cpu': proc.info['cpu_percent'] or 0,
                    'memory': proc.info['memory_percent'] or 0,
                })
            except (psutil.NoSuchProcess, psutil.AccessDenied):
                continue
        return sorted(processes, key=lambda x: x['cpu'], reverse=True)[:limit]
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
@app.route('/')
def index():
    return redirect(url_for('splash'))

@app.route('/splash')
def splash():
    return render_template('splash.html')

@app.route('/entry')
def entry():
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
            return redirect(url_for('dashboard'))
        error = 'Wrong username or password.'
    return render_template('login.html', error=error)

@app.route('/logout')
def logout():
    session.pop('user', None)
    return redirect(url_for('login'))

@app.route('/dashboard')
def dashboard():
    if 'user' not in session:
        return redirect(url_for('login'))
    return render_template('dashboard.html',
        user=session['user'],
        monitor=monitor_running(),
        autokill=autokill_on(),
        alerts=read_log_tail('alerts.log', 8),
        kills=read_log_tail('kills.log', 8),
        alert_count=alert_count(),
        kill_count=kill_count(),
        offline=is_offline(),
        health_score=calculate_health_score(),
    )

@app.route('/usage')
def usage():
    if 'user' not in session:
        return redirect(url_for('login'))
    return render_template('usage.html', user=session['user'])

@app.route('/processes')
def processes():
    if 'user' not in session:
        return redirect(url_for('login'))
    return render_template('processes.html', user=session['user'])

@app.route('/quarantine')
def quarantine():
    if 'user' not in session:
        return redirect(url_for('login'))
    return render_template('quarantine.html', user=session['user'])

@app.route('/schedule')
def schedule():
    if 'user' not in session:
        return redirect(url_for('login'))
    return render_template('schedule.html', user=session['user'])

@app.route('/rules')
def rules():
    if 'user' not in session:
        return redirect(url_for('login'))
    return render_template('rules.html', user=session['user'])

@app.route('/network')
def network():
    if 'user' not in session:
        return redirect(url_for('login'))
    return render_template('network.html', user=session['user'])

# ─────────────────────────────────────────
# NEW: API Endpoints (v4.0)
# ─────────────────────────────────────────
@app.route('/api/metrics')
def api_metrics():
    """Get system metrics as JSON"""
    if 'user' not in session:
        return jsonify({'error': 'Unauthorized'}), 401
    return jsonify(get_system_metrics())

@app.route('/api/processes')
def api_processes():
    """Get process list as JSON"""
    if 'user' not in session:
        return jsonify({'error': 'Unauthorized'}), 401
    return jsonify({'processes': get_process_list()})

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

@app.route('/api/kill_process/<int:pid>', methods=['POST'])
def api_kill_process(pid):
    """Kill a process by PID"""
    if 'user' not in session:
        return jsonify({'error': 'Unauthorized'}), 401
    try:
        import signal
        os.kill(pid, signal.SIGTERM)
        return jsonify({'success': True, 'message': f'Process {pid} terminated'})
    except Exception as e:
        return jsonify({'success': False, 'error': str(e)}), 400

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
    if not raw:
        return

    parts = raw.split()
    base = parts[0].lower()

    # Special shell builtins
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

    # Validate subcommand
    args = parts[1:] if parts[0].lower() == 'shield' else parts[1:]
    sub = args[0].lower() if args else ''
    if sub not in ALLOWED_CMDS:
        socketio.emit('output',
            {'text': f'[ERR] Unknown subcommand "{sub}". Type shield help.', 'type': 'error'},
            to=sid)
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
