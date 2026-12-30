# MSApps RTL Chat

Hebrew-speaking users of Claude Desktop and Cowork often see mixed Hebrew and English text come out scrambled, because the chat renderer's bidirectional (BiDi) handling struggles when several English terms share a line with Hebrew.

This plugin adds one skill, `rtl-chat`, that Claude applies whenever the conversation includes Hebrew. It shapes replies so they stay readable:

- at most one English term per line, placed at the end of the line;
- backticks for technical terms, and fenced code blocks for commands and code;
- short paragraphs, and no bulleted lists for mixed Hebrew and English;
- no Unicode direction marks, which make rendering worse in this environment.

The plugin only changes how Claude formats text. It makes no network calls, stores nothing, and needs no credentials or setup.

## Install

Add the MSApps marketplace (`MSApps-Mobile/claude-plugins`) in Claude, then install **MSApps RTL Chat**.

## Usage

```
/rtl-chat:format-hebrew [text to format]

# Examples:
/rtl-chat:format-hebrew
/rtl-chat:format-hebrew a short status update in Hebrew with English tool names
```

## Support

Open an issue at https://github.com/MSApps-Mobile/claude-plugins/issues.

License: MIT.
