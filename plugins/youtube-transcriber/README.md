# YouTube Transcriber — Claude Plugin by MSApps

Turn YouTube transcripts and caption files **you supply** into clean, timestamped transcripts, then summaries, study guides and vocabulary sheets. The plugin works only on the file or text you give it: it does not open, fetch or read YouTube pages, and it needs no API key.

## What it does

- **Caption files**: attach an `.srt`, `.vtt` or `.sbv` file, get a clean timestamped transcript
- **Pasted transcripts**: paste transcript text, get it cleaned and formatted
- **Playlists and courses**: attach one file per video, get one compiled document
- **Any language**: parsing is language-agnostic, right-to-left text included
- **Study tools**: summaries, chapter lists, vocabulary sheets, flashcards and quizzes from the transcript

## Installation

**Claude Code (CLI):**
```bash
/plugin marketplace add MSApps-Mobile/claude-plugins
/plugin install youtube-transcriber@msapps-plugins
```

**Cowork:**
1. Settings → Plugins → Marketplaces → Add → `MSApps-Mobile/claude-plugins`
2. Search "youtube-transcriber" → Install

## Requirements

- A transcript or caption file you have the right to use, for example:
  - **Your own video:** YouTube Studio → the video → **Subtitles** → download the track (`.srt`, `.vtt` or `.sbv`)
  - A caption file from the creator, a course platform or a subtitle editor
  - Transcript text you copied yourself
- No browser extension, no API key, no account connection

## Usage

Attach the file or paste the text, then ask naturally:

- "Clean up this transcript" + an attached `.srt`
- "Format these captions with timestamps and save them"
- "Summarize this lecture transcript and make a vocabulary sheet"
- "Compile these 8 caption files into one playlist transcript"

If you paste only a YouTube link, the plugin asks you for the transcript or caption file; it does not open the link.

## How it works

1. Reads the caption file or text you supplied
2. Parses the cues and keeps each start time and its text
3. Cleans it: removes styling tags, repeated rolling-caption lines, duplicate cues and sound tags
4. Saves a formatted document (title, source, timestamped lines), and one compiled file for a playlist

Nothing is fetched from YouTube or any other service.

## License

MIT — Free and open source.

## Author

**MSApps** — [msapps.mobi](https://msapps.mobi) | [michal@msapps.mobi](mailto:michal@msapps.mobi)

GitHub: [MSApps-Mobile](https://github.com/MSApps-Mobile)
