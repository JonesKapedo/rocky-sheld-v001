"""Register Rocky Shield v5 API routes onto the existing Flask app."""
import os
import subprocess
from flask import jsonify, session, request, render_template

from engine import (
    recent_threat_events,
    system_posture,
    threat_level,
    append_threat_event,
    monitor_running,
    autokill_on,
)


def register(app):
    @app.route('/widget')
    def widget_page():
        if 'user' not in session and not _skip():
            return jsonify({'error': 'Unauthorized'}), 401
        return render_template(
            'widget.html',
            user=session.get('user', 'operator'),
            monitor=monitor_running(),
            autokill=autokill_on(),
            page='widget',
        )

    @app.route('/api/posture')
    def api_posture():
        if 'user' not in session and not _skip():
            return jsonify({'error': 'Unauthorized'}), 401
        return jsonify(system_posture())

    @app.route('/api/threats')
    def api_threats():
        if 'user' not in session and not _skip():
            return jsonify({'error': 'Unauthorized'}), 401
        return jsonify({
            'threat': threat_level(),
            'events': recent_threat_events(50),
        })

    @app.route('/api/threat_level')
    def api_threat_level():
        if 'user' not in session and not _skip():
            return jsonify({'error': 'Unauthorized'}), 401
        return jsonify(threat_level())

    @app.route('/api/widget/state')
    def api_widget_state():
        if 'user' not in session and not _skip():
            return jsonify({'error': 'Unauthorized'}), 401
        tl = threat_level()
        health = max(0, min(100, 100 - int(tl.get('score') or 0)))
        return jsonify({
            'monitor': monitor_running(),
            'autokill': autokill_on(),
            'health': health,
            'threat': tl,
            'kills': len(recent_threat_events(30)),
        })

    @app.route('/api/widget/action', methods=['POST'])
    def api_widget_action():
        if 'user' not in session and not _skip():
            return jsonify({'error': 'Unauthorized'}), 401
        data = request.get_json(silent=True) or {}
        action = (data.get('action') or '').strip()
        allowed = {
            'shield quick',
            'shield',
            'shield start',
            'shield stop',
            'shield autokill on',
            'shield autokill off',
            'shield status',
        }
        if action not in allowed:
            return jsonify({'ok': False, 'error': 'action not allowed'}), 400
        script = os.path.expanduser('~/.rocky-shield/rockyshield.sh')
        if not os.path.isfile(script):
            # repo-relative fallback
            here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
            cand = os.path.join(here, 'rockyshield.sh')
            if os.path.isfile(cand):
                script = cand
        try:
            parts = action.split()
            # shield quick → rockyshield.sh quick
            args = [script] + parts[1:]
            subprocess.Popen(
                args,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            append_threat_event({
                'severity': 'info',
                'action': 'widget',
                'category': 'control',
                'summary': f'Widget action: {action}',
            })
            return jsonify({'ok': True, 'action': action})
        except Exception as e:
            return jsonify({'ok': False, 'error': str(e)}), 500

    @app.route('/api/intel/status')
    def api_intel_status():
        if 'user' not in session and not _skip():
            return jsonify({'error': 'Unauthorized'}), 401
        from intel import intel_status
        return jsonify(intel_status())

    @app.route('/api/intel/scan', methods=['POST', 'GET'])
    def api_intel_scan():
        if 'user' not in session and not _skip():
            return jsonify({'error': 'Unauthorized'}), 401
        from intel import scan_paths, intel_status
        home = os.path.expanduser('~')
        candidates = []
        for rel in (
            '.bashrc', '.zshrc', '.profile',
            '.config', '.local/bin',
        ):
            p = os.path.join(home, rel)
            if os.path.isfile(p):
                candidates.append(p)
            elif os.path.isdir(p):
                try:
                    for name in os.listdir(p)[:30]:
                        fp = os.path.join(p, name)
                        if os.path.isfile(fp):
                            candidates.append(fp)
                except Exception:
                    pass
        path = request.args.get('path') or (request.json or {}).get('path') if request.is_json else None
        if path and os.path.exists(path):
            candidates.insert(0, path)
        result = scan_paths(candidates, limit=50)
        for hit in result.get('hits') or []:
            findings = hit.get('findings') or []
            rep = hit.get('reputation')
            if rep:
                append_threat_event({
                    'severity': rep.get('severity', 'high'),
                    'action': 'reputation',
                    'category': 'hash',
                    'summary': f"Hash reputation: {rep.get('name') or hit.get('sha256')}",
                    'name': hit.get('path'),
                })
            for f in findings:
                append_threat_event({
                    'severity': f.get('severity', 'high'),
                    'action': 'intel_hit',
                    'category': f.get('category', 'malware'),
                    'summary': f.get('description') or f.get('rule') or 'intel match',
                    'name': hit.get('path'),
                })
        result['status'] = intel_status()
        return jsonify(result)


def _skip():
    v = os.environ.get('ROCKY_SHIELD_SKIP_AUTH', '').strip().lower()
    return v in ('1', 'true', 'yes', 'on')
