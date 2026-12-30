# YouTube Transcriber

Format and work with YouTube transcripts and caption files that the user supplies (SRT, VTT, SBV or pasted text). The plugin does not open, fetch or read YouTube pages, does not use browser automation, and calls no API.

## Available Tools/Skills

- **Single transcript**: parse and clean one caption file or pasted transcript into timestamped text
- **Playlist / course compilation**: combine several supplied caption files into one organised document
- **Multi-language support**: parsing is language-agnostic, right-to-left text included

## How It Works

1. The user attaches a caption file (`.srt`, `.vtt`, `.sbv`) or pastes transcript text
2. The skill parses the cues (start time + text)
3. It cleans styling tags, rolling-caption repeats, duplicates and sound tags
4. It formats and saves a structured document

If the user gives only a YouTube URL, the skill asks for the transcript or caption file and does not open the URL.

## Supported Workflows

### Educational Tools
- **Vocabulary Sheets**: Extract unique terms and definitions from lectures
- **Study Guides**: Create study materials from the transcript
- **Summaries**: Generate concise summaries from full transcripts
- **Quiz Creation**: Develop practice questions from transcript content

### Batch Processing
- **Playlist Compilation**: Combine one supplied file per video into a single document
- **Organized Output**: Each video's section carries its title and source file; one file per video too, when the user asks for them

### Content Repurposing
- **Blog Posts**: Convert transcripts to written articles
- **Social Media**: Extract quotable snippets for social posts
- **Documentation**: Use transcripts as a documentation source

## Configuration

**Requirements**:
- A transcript or caption file the user has the right to use (for their own videos, YouTube Studio → Subtitles → download)
- No browser extension, API key or account connection

## Best Practices

- Always verify caption accuracy, especially for technical content
- Use timestamps for reference when creating study materials
- Store transcripts with video title, source file and date for organization
- Note in the header when captions are auto-generated
- Never read YouTube pages to fill in a missing transcript: ask the user for the file
