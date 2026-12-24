---
name: backup-status
description: Check the status of the last backup
argument-hint: "[no arguments]"
---

Check backup health (read-only):

1. **Config**: confirm the plugin options `upload_url` and `api_key` are set (`claude plugin configure session-backup` lists unset options). Do not print the key.
2. **Drive check**: ask the user to open the `Cowork-Backups` folder in their Drive, or list it through their Google Drive connector if one is installed.
3. **Report**: last backup date (file modification times), files present and sizes, any missing components (skills, plugins, docs), and whether the user has a scheduled task for `/backup-now`.
