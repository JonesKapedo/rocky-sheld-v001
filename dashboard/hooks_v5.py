"""Register Rocky Shield v5 API routes onto the existing Flask app."""
import os
from flask import jsonify, session, request

from engine import recent_threat_events, system_posture, threat_level, append_threat_event


def register(app):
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
        # Optional explicit path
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
