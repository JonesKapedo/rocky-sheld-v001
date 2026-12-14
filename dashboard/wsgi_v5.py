"""v5 entrypoint: classic app + threat APIs + background mode + live metrics."""
import os
import time
import sys

from app import app, socketio, init_db
import app as app_mod

try:
    import psutil
except Exception:
    psutil = None

# Enrich metrics with load + uptime without rewriting app.py
_orig_gsm = getattr(app_mod, 'get_system_metrics', None)

def get_system_metrics():
    m = _orig_gsm() if callable(_orig_gsm) else {}
    if not isinstance(m, dict):
        m = {}
    if psutil is not None:
        try:
            m['load_1m'] = round(psutil.getloadavg()[0], 2)
        except Exception:
            m.setdefault('load_1m', None)
        try:
            m['uptime_seconds'] = int(time.time() - psutil.boot_time())
        except Exception:
            m.setdefault('uptime_seconds', None)
        try:
            m['process_count'] = len(psutil.pids())
        except Exception:
            pass
    return m

if callable(_orig_gsm):
    app_mod.get_system_metrics = get_system_metrics

try:
    from hooks_v5 import register
    register(app)
except Exception as e:
    print(f'[rocky-shield] v5 hooks not loaded: {e}')

try:
    from routes_background import register_background_routes
    register_background_routes(app, require_auth=False)
except Exception as e:
    print(f'[rocky-shield] background routes not loaded: {e}')

if __name__ == '__main__':
    init_db()
    port = int(os.environ.get('PORT', 5000))
    socketio.run(app, host='0.0.0.0', port=port, debug=False, allow_unsafe_werkzeug=True)
