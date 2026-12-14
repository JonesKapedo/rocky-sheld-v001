"""Register /api/background_mode on the Flask app."""
from flask import jsonify, request, session
from background_mode import is_background_mode, set_background_mode, shield_dir
import os


def register_background_routes(app, require_auth=True):
    @app.route('/api/background_mode', methods=['GET', 'POST'])
    def api_background_mode():
        if require_auth and 'user' not in session:
            return jsonify({'error': 'auth'}), 401
        if request.method == 'GET':
            return jsonify({'enabled': is_background_mode()})
        data = request.get_json(silent=True) or {}
        enabled = bool(data.get('enabled'))
        set_background_mode(enabled)
        if enabled:
            try:
                pid_file = os.path.join(shield_dir(), 'monitor.pid')
                if os.path.exists(pid_file):
                    with open(pid_file) as f:
                        pid = int(f.read().strip())
                    import subprocess
                    subprocess.run(['renice', '-n', '15', '-p', str(pid)], check=False,
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except Exception:
                pass
        return jsonify({'enabled': enabled, 'ok': True})
