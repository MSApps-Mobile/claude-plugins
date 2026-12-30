---
name: backup-now
description: Run an immediate backup of Cowork skills, plugins and docs to your own Google Drive
argument-hint: "[no arguments]"
---

Run the `session-backup` skill now:

1. Build zips of skills, plugins and the Claude docs folder (credential-like files excluded)
2. Show the user the file list and destination, and wait for a yes
3. Upload with `scripts/upload.py` to the `Cowork-Backups` folder on the user's own Google Drive
4. Report results with Drive links
