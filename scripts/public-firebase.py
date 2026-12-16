#!/usr/bin/env python3
"""Write the Firebase client setting of the official public app for one build.

usage: scripts/public-firebase.py APP_ID OUTPUT_FILE
It reads MODORI_PUBLIC_GOOGLE_SERVICES_JSON. Its values end up in the app and cannot send anything.
"""
import json
import os
import sys
from pathlib import Path


def load(text, app_id):
    """The setting, if it belongs to this app alone. Another app in it means another project."""
    if not text:
        sys.exit('branding/public.json names a push relay, so MODORI_PUBLIC_GOOGLE_SERVICES_JSON is required')
    if 'private_key' in text:
        sys.exit('This is a service account key. The app needs google-services.json')
    try:
        data = json.loads(text)
        apps = [client['client_info']['android_client_info']['package_name'] for client in data['client']]
        keys = [key['current_key'] for client in data['client'] for key in client['api_key']]
    except (ValueError, KeyError, TypeError):
        sys.exit('MODORI_PUBLIC_GOOGLE_SERVICES_JSON is not a google-services.json file')
    if apps != [app_id]:
        sys.exit(f'The Firebase project must hold only {app_id}, not {", ".join(apps) or "nothing"}')
    if len(keys) != 1:
        sys.exit('The Firebase setting must hold one API key')
    return data, keys[0]


if __name__ == '__main__':
    app_id, output = sys.argv[1:]
    data, _ = load(os.environ.get('MODORI_PUBLIC_GOOGLE_SERVICES_JSON', ''), app_id)
    Path(output).write_text(json.dumps(data), encoding='utf8')
