"""Register Rocky Shield v5 API routes onto the existing Flask app."""
from flask import jsonify, session

from engine import recent_threat_events, system_posture, threat_level


def register(app):
    @app.route('/api/posture')
    def api_posture():
        if 'user' not in session and not _skip(app):
            return jsonify({'error': 'Unauthorized'}), 401
        return jsonify(system_posture())

    @app.route('/api/threats')
    def api_threats():
        if 'user' not in session and not _skip(app):
            return jsonify({'error': 'Unauthorized'}), 401
        return jsonify({
            'threat': threat_level(),
            'events': recent_threat_events(50),
        })

    @app.route('/api/threat_level')
    def api_threat_level():
        if 'user' not in session and not _skip(app):
            return jsonify({'error': 'Unauthorized'}), 401
        return jsonify(threat_level())


def _skip(app):
    import os
    v = os.environ.get('ROCKY_SHIELD_SKIP_AUTH', '').strip().lower()
    return v in ('1', 'true', 'yes', 'on')
