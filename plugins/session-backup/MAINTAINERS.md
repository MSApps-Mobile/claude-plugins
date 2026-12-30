# Session Backup — Claude guide

Backs up skills, plugins and the Claude docs folder to the user's own Google Drive via `scripts/upload.py`.

Hard rules:
- Show the zip list and destination and get a yes before uploading.
- Upload only `.zip` files, only to script.google.com (enforced by `scripts/upload.py`).
- Never read credential files (`~/.cowork-gdrive-config.json`, `.env`, keychain, shell profiles). URL and key come from plugin options `upload_url` / `api_key`.
- Never delete user files; remove only the temp zips this run created.
- Never write shell/git/package/Claude settings; never create launchd or cron jobs. Scheduling is a user-created Cowork scheduled task.

Commands: `/backup-now`, `/backup-setup`, `/backup-status`.
