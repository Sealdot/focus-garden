"""Explicit service profiles. Production never falls back to a development identity or listener."""
import json
import os
from pathlib import Path
from urllib.parse import urlsplit

if __package__:
    from .storage import DEFAULT_DB
else:
    from storage import DEFAULT_DB


def load_config(path=None, environ=None):
    env = os.environ if environ is None else environ
    cfg = json.loads(Path(path).read_text()) if path else {}
    keys = {'APP_ENV','PUBLIC_BASE_URL','DATA_DIR','BACKUP_DIR','AUTH_MODE','STORAGE_DRIVER','ACCOUNT_ID',
            'LIBRARY_ID','INSTANCE_ID','TLS_CERT','TLS_KEY','BIND_HOST','PORT'}
    if set(cfg) - keys:
        raise ValueError('unknown config keys: ' + ','.join(sorted(set(cfg)-keys)))
    cfg.update({k:env[k] for k in keys if k in env})
    stage = cfg.get('APP_ENV','local')
    if stage not in ('local','mock','production'):
        raise ValueError('APP_ENV must be local, mock or production')
    if stage == 'production':
        for k in keys - {'PORT','BIND_HOST'}:
            if not cfg.get(k) or str(cfg[k]).startswith('FILL_'):
                raise ValueError('missing production setting ' + k)
    defaults = dict(APP_ENV=stage, DATA_DIR=str(DEFAULT_DB.parent), AUTH_MODE='device-pair',
                    STORAGE_DRIVER='disk', BIND_HOST='127.0.0.1', PORT=8743,
                    PUBLIC_BASE_URL='http://127.0.0.1:8743')
    cfg = {**defaults, **cfg}
    if cfg['AUTH_MODE'] != 'device-pair' or cfg['STORAGE_DRIVER'] != 'disk':
        raise ValueError('supported values are AUTH_MODE=device-pair, STORAGE_DRIVER=disk')
    for key in ('LIBRARY_ID','INSTANCE_ID'):
        value=cfg.get(key)
        if value is not None and (not isinstance(value,str) or not value or
                                  any(ord(char)<33 or ord(char)>126 for char in value)):
            raise ValueError(key+' must contain printable ASCII characters without spaces')
    u = urlsplit(cfg['PUBLIC_BASE_URL'])
    if u.scheme not in ('http','https') or not u.hostname or u.username or u.password or u.path not in ('','/') or u.query or u.fragment:
        raise ValueError('invalid PUBLIC_BASE_URL')
    if stage == 'production' and u.scheme != 'https':
        raise ValueError('production requires HTTPS')
    if bool(cfg.get('TLS_CERT')) != bool(cfg.get('TLS_KEY')) or (u.scheme == 'https' and not cfg.get('TLS_CERT')):
        raise ValueError('configure TLS_CERT and TLS_KEY for HTTPS')
    if stage == 'production' and not all(Path(cfg[k]).expanduser().is_absolute() for k in ('DATA_DIR','BACKUP_DIR','TLS_CERT','TLS_KEY')):
        raise ValueError('production paths must be absolute')
    for k in ('TLS_CERT','TLS_KEY'):
        if cfg.get(k) and not Path(cfg[k]).expanduser().is_file():
            raise ValueError(k + ' file unavailable')
    cfg['DATA_DIR'] = Path(cfg['DATA_DIR']).expanduser().resolve()
    cfg['BACKUP_DIR'] = Path(cfg.get('BACKUP_DIR') or cfg['DATA_DIR'].parent/'ShijingBackups').expanduser().resolve()
    if cfg['BACKUP_DIR'] == cfg['DATA_DIR'] or cfg['DATA_DIR'] in cfg['BACKUP_DIR'].parents:
        raise ValueError('BACKUP_DIR must be outside DATA_DIR')
    if stage == 'production':
        for key in ('DATA_DIR','BACKUP_DIR'):
            if not cfg[key].is_dir() or not os.access(cfg[key],os.W_OK|os.X_OK):
                raise ValueError(key + ' is not an accessible writable directory')
    cfg['PORT'] = int(cfg['PORT'])
    if not 1 <= cfg['PORT'] <= 65535:
        raise ValueError('PORT outside valid range')
    return cfg
