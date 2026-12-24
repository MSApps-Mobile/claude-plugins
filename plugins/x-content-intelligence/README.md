# X Content Intelligence

Analyze X (Twitter) posts you paste or export, and generate community-matched content.

## What it does

This plugin gives Claude two capabilities for working with X (Twitter):

**X Insights** — Analyze posts you provide to understand communities, trends, engagement patterns, and conversations.

**X Content Generator** — Create posts, threads, replies, and content calendars that match a target community's tone and topics. Works standalone or paired with X Insights for data-driven content creation.

The plugin does not collect posts from X. You supply them, by pasting them or attaching an export.

## Use cases

- Analyze a community's tone, topics, and engagement patterns before posting
- Find the themes and conversations in a set of posts you saved
- Generate posts that sound natural to a specific audience
- Build weekly content calendars with varied post types
- Draft thoughtful replies to boost engagement

## Requirements

None. No connector, account, or API key is needed.

## Install

```
/plugin install x-content-intelligence@msapps-plugins
```

## Skills

| Skill | Trigger examples |
|-------|-----------------|
| **x-insights** | "analyze these tweets", "what themes are in these posts", "analyze this X community" |
| **x-content-generator** | "write a tweet about...", "create a content calendar for X", "draft a reply to this post" |

## Examples

**Community analysis:**
> "Here are 100 posts about AI agents. Tell me which topics come up most and what tone resonates"

**Content generation:**
> "Based on those insights, write 5 posts that would fit naturally in that community"

**Content calendar:**
> "Create a 2-week content calendar for posting about developer tools on X, 3 posts per week"

**Export review:**
> "I attached an export of my posts. Which ones got the most replies, and why?"

## Usage

```
/x-content-intelligence:insights <pasted posts or exported file>

# Examples:
/x-content-intelligence:insights what themes are in these posts: <paste posts>
/x-content-intelligence:insights analyze the export I attached

/x-content-intelligence:write <topic> [format]

# Examples:
/x-content-intelligence:write a thread about plugin security
/x-content-intelligence:write three posts about our launch
```

## License

MIT
