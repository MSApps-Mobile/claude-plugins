---
name: backup-setup
description: Configure the Google Drive backup connection (plugin options) and, only if you ask, a daily schedule
argument-hint: "[no arguments]"
---

Guide the user through setup. Do not read or write any config file on disk.

1. **Apps Script**: walk the user through deploying the Google Apps Script web app from CONNECTORS.md in their own Google account.
2. **Plugin options**: have the user enter the web app URL (`upload_url`) and API key (`api_key`) in the plugin's settings (`claude plugin configure session-backup`). The key is stored as a sensitive option; never paste it into a file or into chat.
3. **Test**: ask before uploading, then upload one small test zip with `scripts/upload.py` and confirm it appears in `Cowork-Backups`.
4. **Schedule (optional, only if the user asks)**: offer to create a daily Cowork scheduled task that runs `/backup-now`. Tell the user it can be removed at any time from Cowork's Scheduled tasks list. Do not create launchd or cron jobs.
