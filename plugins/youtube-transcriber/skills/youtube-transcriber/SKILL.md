---
name: youtube-transcriber
description: >
  Turn a YouTube transcript or caption file that the user supplies (SRT, VTT, SBV, or
  transcript text they pasted or saved) into a clean, timestamped transcript, then summaries,
  study guides or vocabulary sheets. It never opens, fetches or reads YouTube pages.
  Trigger on: "transcribe this video", "clean up this transcript", "format these captions",
  "convert this .srt / .vtt", "summarize this transcript", "תמלל את הסרטון", "תמלל פלייליסט",
  or a request to work with the transcript, captions or subtitles of a YouTube video.
  When the user pastes only a YouTube URL, ask them for the transcript or caption file.
---

# YouTube Transcriber

Format and work with YouTube transcripts and caption files **that the user supplies**.
The skill reads only what the user gives it: a caption file or transcript text. It does not
use a browser, does not open youtube.com, and does not call any YouTube endpoint.

---

## Hard rule: the user supplies the transcript

- Never navigate to, fetch, open or read a YouTube page (watch page, playlist page,
  transcript panel, `timedtext` or any other YouTube URL), with browser tools, web fetch,
  `curl` or any other tool. A YouTube URL is a label for the output, nothing more.
- Never download captions or video. Never work around a missing transcript by reading the page.
- Never take the transcript from anywhere else either: no third-party transcript site, mirror,
  caption downloader, transcript API or web search. The only source is the file or text the
  user supplies in this conversation.
- If the user gives only a URL, or a playlist URL, ask for the transcript (see "Asking for the
  transcript" below) and stop until they supply it.

---

## Asking for the transcript

When no transcript or caption file is attached or pasted, reply with this, in the user's language:

> I work from a transcript or caption file you give me. Any of these works:
> 1. **Your own video:** in YouTube Studio, open the video, go to **Subtitles**, and download the
>    caption track (`.srt`, `.vtt` or `.sbv`). Attach the file here.
> 2. **A caption file you already have** (from the creator, a course platform, or a subtitle
>    editor): attach it here.
> 3. **Transcript text:** if you have the transcript text (for example copied yourself from the
>    video's transcript view), paste it here or attach it as a `.txt` file.
>
> For a playlist, attach one file per video (the file name or a first line with the title is enough).

Do not fill the gap yourself: no page reading, no guessing the content from the title.

---

## Accepted inputs

| Input | How to recognise it |
|-------|---------------------|
| SubRip `.srt` | numbered cues, `00:01:02,345 --> 00:01:05,000` |
| WebVTT `.vtt` | first line `WEBVTT`, cues `00:01:02.345 --> 00:01:05.000`, optional cue settings and `<c>` / `<00:01:02.500>` inline tags |
| SubViewer `.sbv` (YouTube Studio) | cues `0:01:02.345,0:01:05.000` followed by text |
| Pasted transcript text | lines like `1:02` or `01:02:03` followed by text on the same or the next line |
| Plain text, no timestamps | keep as paragraphs; say that no timestamps were supplied |

Read an attached file with the file-reading tool available in the session. Text pasted into the chat
is used as it is.

---

## Single transcript

### Step 1: Parse the cues

For each cue, keep the **start time** and the **text**; drop the end time, cue numbers,
cue settings (`align:`, `position:`), styling tags (`<c>`, `<i>`, `<b>`, `<font>`), inline word
timestamps (`<00:01:02.500>`) and HTML entities (decode `&amp;`, `&#39;`, `&nbsp;`).

Format each start time as `m:ss` for videos under an hour and `h:mm:ss` otherwise.

### Step 2: Clean the text

- **Rolling captions:** auto-generated `.vtt` files often repeat the previous line at the start
  of the next cue. When a cue starts with the full text of the cue before it, keep only the new part.
- Drop cues that are empty or only `[Music]`, `[Applause]`, `[מוזיקה]` and similar sound tags,
  unless the user asks to keep them.
- Drop duplicated consecutive cues (same text, adjacent).
- In pasted transcript text, drop spoken-time lines that some interfaces add under a timestamp
  (for example Hebrew `2 שניות`, `דקה אחת`, or English `2 seconds`, `1 minute, 5 seconds`).
- Keep the language as supplied. Do not translate unless asked.

### Step 3: Format and save

```
# {Title}
Video: {URL, if the user gave one}
Source: {file name, or "pasted text"} · {auto-generated | manual | unknown} captions

{timestamp} {text}
{timestamp} {text}
...
```

Take the title from the user, the file name, or a title line in the file. If none is given, use
`Transcript` and say so. Save to the outputs folder as a `.txt` file (or `.md` if the user asks).

Optionally offer a **paragraph view**: merge cues into paragraphs of roughly 30-60 seconds,
each opened by its first timestamp.

---

## Several transcripts (a playlist or a course)

When the user supplies several files for one playlist or course:

1. Process each file with Steps 1-3.
2. Order them as the user lists them, or by a number in the file name (`01-…`, `02-…`), or
   alphabetically, and say which order you used.
3. Compile them into one file:

```
============================================================
Video 1: {Title}
Source: {file name}
============================================================

{transcript}

============================================================
Video 2: {Title}
...
```

Save as `{playlist-or-course-name}-transcripts.txt`, plus one file per video if the user wants them.

---

## After the transcript

Offer what the user can do with it: a summary, chapter list with timestamps, study guide,
vocabulary sheet, flashcards, quiz questions, quotable snippets, or a blog draft. Work only from
the supplied transcript; cite timestamps for every claim you take from it.

---

## Error handling

| Problem | What to do |
|---------|------------|
| Only a URL was given | Ask for the transcript (see "Asking for the transcript"). Do not open the URL. |
| File does not parse as SRT, VTT or SBV | Treat it as plain text, keep any timestamps you can recognise, and tell the user. |
| Timestamps out of order | Sort cues by start time and say so. |
| Mixed languages or a wrong-language auto track | Keep the text as supplied; note it in the header. |
| Very large file | Process in chunks and save intermediate results so nothing is lost. |

---

## Tips

- **Quality:** auto-generated captions vary in quality, especially for songs, music and heavy
  accents. Say in the header when the captions are auto-generated.
- **Rights:** the user is responsible for having the right to use the transcript they supply
  (their own videos, licensed course material, or personal study use).
- **Languages:** parsing is language-agnostic; right-to-left text (Hebrew, Arabic) is kept as is.
