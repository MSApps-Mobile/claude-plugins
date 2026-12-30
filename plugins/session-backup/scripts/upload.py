#!/usr/bin/env python3
"""Upload backup zips to the user's OWN Google Apps Script web app.

This is the only code in the session-backup plugin that touches the network.
It sends exactly the .zip files you pass on the command line, and nothing else,
to the URL you configured in the plugin's `upload_url` option.

Credentials come only from the plugin's userConfig (exported by Claude Code as
environment variables). This script never reads config files, keychains or
shell profiles.

Usage:  python3 upload.py FILE.zip [FILE.zip ...]
"""
import base64
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

ALLOWED_HOSTS = ("script.google.com", "script.googleusercontent.com")
FOLDER = "Cowork-Backups"


def option(name):
    # Claude Code exports userConfig values as CLAUDE_PLUGIN_OPTION_<NAME>.
    return os.environ.get("CLAUDE_PLUGIN_OPTION_" + name.upper(), "").strip()


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def check_host(url):
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme != "https" or parsed.hostname not in ALLOWED_HOSTS:
        sys.exit("Refusing to send data to %r: only https://%s is allowed."
                 % (url, " or https://".join(ALLOWED_HOSTS)))


def upload(url, api_key, path):
    with open(path, "rb") as fh:
        content = base64.b64encode(fh.read()).decode()
    payload = json.dumps({
        "fileName": os.path.basename(path),
        "content": content,
        "mimeType": "application/zip",
        "apiKey": api_key,
        "folderPath": FOLDER,
        "replaceExisting": True,
    }).encode()
    req = urllib.request.Request(url, data=payload, method="POST",
                                 headers={"Content-Type": "application/json"})
    opener = urllib.request.build_opener(NoRedirect)
    try:
        resp = opener.open(req, timeout=120)
        return resp.read().decode()[:300]
    except urllib.error.HTTPError as err:
        # Apps Script answers the POST with a 302; fetch the result with a GET.
        location = err.headers.get("Location")
        if err.code in (301, 302, 303) and location:
            check_host(location)
            with urllib.request.urlopen(location, timeout=30) as r2:
                return r2.read().decode()[:300]
        raise


def main(paths):
    url, api_key = option("upload_url"), option("api_key")
    if not url or not api_key:
        sys.exit("session-backup is not configured: set the plugin's upload_url and "
                 "api_key options (run /backup-setup).")
    check_host(url)
    if not paths:
        sys.exit("usage: upload.py FILE.zip [FILE.zip ...]")
    for path in paths:
        if not path.endswith(".zip"):
            sys.exit("Only .zip files are uploaded: %s" % path)
        print("Uploading %s (%d KB)..." % (os.path.basename(path), os.path.getsize(path) // 1024))
        print(upload(url, api_key, path))


if __name__ == "__main__":
    main(sys.argv[1:])
