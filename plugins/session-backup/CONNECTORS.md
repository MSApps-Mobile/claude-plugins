# Connectors

## Required: your own Google Drive upload web app

The plugin uploads to a Google Apps Script web app **that you deploy in your own Google account**. It is the only network destination (`script.google.com`).

### Setup

1. Create an Apps Script project that accepts the POST payload below, checks `apiKey` against a secret you choose, and writes the file into the `Cowork-Backups` folder of your Drive.
2. Deploy it as a web app and copy its URL.
3. Enter the URL as the plugin option `upload_url` and your secret as `api_key` (sensitive). Do not store the key in a file.

### POST payload format

```json
{
  "fileName": "skills-backup.zip",
  "content": "<base64-encoded file>",
  "mimeType": "application/zip",
  "apiKey": "YOUR_API_KEY",
  "folderPath": "Cowork-Backups",
  "replaceExisting": true
}
```

### Expected response

```json
{
  "success": true,
  "fileId": "...",
  "fileName": "skills-backup.zip",
  "fileUrl": "https://drive.google.com/file/d/.../view",
  "folderName": "Cowork-Backups",
  "size": 3415966
}
```

Apps Script answers the POST with a 302 redirect; `scripts/upload.py` follows it with a GET (restricted to `script.googleusercontent.com`) to read the JSON result.
