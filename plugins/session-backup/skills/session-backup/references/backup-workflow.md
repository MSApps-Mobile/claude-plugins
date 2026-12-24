# Backup Workflow Reference

## Architecture

```
your machine
  ├── skills folder        → skills-backup.zip
  ├── Claude docs folder   → claude-docs-backup.zip (or two parts if > 30 MB)
  └── plugins folder       → plugins-backup.zip
                                  │  scripts/upload.py (HTTPS POST, .zip only)
                                  ▼
              YOUR Google Apps Script web app (script.google.com)
                                  ▼
                   YOUR Google Drive: Cowork-Backups/
```

No other destination exists. Credential-like files and the backup config are excluded from every zip.

## Why split uploads?

Apps Script has a ~50 MB payload limit per request. The Claude docs folder can be large even after exclusions, so it can be split into parts.

## Exclusions (always)

`node_modules/`, `.git/`, `.next/`, images (`png/jpg/jpeg/gif`), `*.pyc`, `package-lock.json`, `credentials/`, `.env*`, `*.pem`, `*.key`, `.netrc`, `id_rsa*`, `cowork-gdrive-config.json`.

## Error handling

| Error | Cause | Recovery |
|-------|-------|----------|
| 413 Entity Too Large | Payload exceeds Apps Script limit | Split the component further |
| Refusing to send data to ... | URL host is not script.google.com | Fix `upload_url` |
| not configured | Options unset | Run /backup-setup |

## Scheduling

Optional and user-created: a Cowork scheduled task that runs `/backup-now`. Remove it from Cowork's Scheduled tasks list. Each run overwrites the previous backup.
