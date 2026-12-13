"""v5 entrypoint: load classic app + register unified threat APIs."""
import os

from app import app, socketio, init_db

try:
    from hooks_v5 import register
    register(app)
except Exception as e:
    print(f'[rocky-shield] v5 hooks not loaded: {e}')

if __name__ == '__main__':
    init_db()
    port = int(os.environ.get('PORT', 5000))
    socketio.run(app, host='0.0.0.0', port=port, debug=False, allow_unsafe_werkzeug=True)
