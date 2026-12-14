import os


def shield_dir():
    return os.path.expanduser('~/.rocky-shield')


def _bg_mode_file():
    return os.path.join(shield_dir(), 'background.mode')


def is_background_mode():
    return os.path.exists(_bg_mode_file())


def set_background_mode(enabled: bool):
    path = _bg_mode_file()
    if enabled:
        os.makedirs(shield_dir(), exist_ok=True)
        with open(path, 'w') as f:
            f.write('1\n')
    else:
        try:
            os.remove(path)
        except FileNotFoundError:
            pass
