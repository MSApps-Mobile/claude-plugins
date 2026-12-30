# Session Backup — Claude Plugin by MSApps

Back up your Cowork environment (skills, plugins, Claude docs) to **your own** Google Drive.

## What is sent where

- **What is sent:** three zip files you can see before they go: your skills folder, your plugins folder, and your Claude docs folder (default `~/Documents/Claude`). These can contain your own notes and project files. Credential-like files (`.env*`, `*.pem`, `*.key`, `.netrc`, `id_rsa*`, any `credentials/` folder, `cowork-gdrive-config.json`) and `node_modules`, `.git`, images and lock files are excluded.
- **Where it goes:** only to the Google Apps Script web app **you** deployed in your own Google account (`https://script.google.com/...`), which saves the zips into a `Cowork-Backups` folder in your Drive. `scripts/upload.py` refuses any other host. MSApps receives nothing and has no server in this flow.
- **When:** only when you run `/backup-now`, or from a Cowork scheduled task **you** create. Before each manual upload Claude lists the files and destination and waits for your yes.
- **Credentials:** the web app URL and API key are plugin options (`upload_url`, `api_key`; the key is stored as a sensitive option). The plugin never reads credential files, keychains, shell profiles or tokens from your machine.

## What it never does

- Delete your files (it only removes the temporary zips it creates itself).
- Write to `~/.zshrc`, `.bashrc`, git config, package files or Claude settings.
- Install launchd/cron jobs or anything that keeps running after you uninstall it. Scheduling is a Cowork scheduled task you create; delete it from Cowork's Scheduled tasks list to stop it.

## Commands

| Command | Description |
|---------|-------------|
| `/backup-setup` | Configure the connection (plugin options); optionally set up a daily schedule if you ask |
| `/backup-now` | Run an immediate backup (asks before uploading) |
| `/backup-status` | Check last backup status (read-only) |

## How it works

1. Build zips of each component in a private temporary directory, with the exclusions above.
2. Show you the zip list and destination, and wait for your yes.
3. Upload each zip to the `Cowork-Backups` folder of your Drive with `replaceExisting: true` (each run replaces the previous backup).
4. Delete the temporary zips.

Zips are kept small (usually under 10 MB base64) by the exclusions; a large docs folder may be split into two parts.

## Installation

**Claude Code (CLI):**
```bash
/plugin marketplace add MSApps-Mobile/claude-plugins
/plugin install session-backup@msapps-plugins
```

**Cowork:**
1. Settings → Plugins → Marketplaces → Add → `MSApps-Mobile/claude-plugins`
2. Search "session-backup" → Install

## Requirements

- Your own Google Apps Script upload web app (see [CONNECTORS.md](CONNECTORS.md))
- Python 3 (for `scripts/upload.py`)
- Claude Code (runs commands on your machine) or Claude Cowork (run the upload step on the Mac side, because the Cowork VM proxy blocks `script.google.com`)

## Usage

```
/session-backup:backup-now [no arguments]

# Examples:
/session-backup:backup-now

/session-backup:backup-setup [no arguments]

# Examples:
/session-backup:backup-setup

/session-backup:backup-status [no arguments]

# Examples:
/session-backup:backup-status
```

## License

MIT — Free and open source.

## Author

**MSApps** — [msapps.mobi](https://msapps.mobi) | [michal@msapps.mobi](mailto:michal@msapps.mobi)
