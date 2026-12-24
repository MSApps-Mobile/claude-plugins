# Toggl Time Tracker Plugin

Track time and pull reports from Toggl Track, right from Claude. Start timers, stop timers, log hours, and get weekly summaries — all by just asking.

## What you can do

- "Start a timer for client meeting" — starts a running timer in Toggl
- "Stop the timer" — stops whatever's running and shows the duration
- "What am I tracking?" — shows the current running timer
- "Log 2 hours for code review yesterday" — creates a completed time entry
- "Show my time this week" — pulls a weekly summary grouped by project
- "List my projects" — shows active Toggl projects

## Setup (one-time)

1. Get your API token from https://track.toggl.com/profile (scroll to "API Token")
2. Install and enable the plugin. Claude Code asks for your **Toggl API token** (a masked option, e.g. `YOUR_TOGGL_API_TOKEN`) and keeps it in your system's secure credential store. There is no config file to create.

The token is sent only to `api.track.toggl.com`, by the plugin's bundled MCP server. Claude never sees it. Your workspace is looked up automatically.

## Installation

**Claude Code (CLI):**
```bash
/plugin marketplace add MSApps-Mobile/claude-plugins
/plugin install toggl-time-tracker@msapps-plugins
```

**Cowork:**
1. Settings → Plugins → Marketplaces → Add → `MSApps-Mobile/claude-plugins`
2. Search "toggl-time-tracker" → Install

## Requirements

- A Toggl Track account (free tier works)
- One of the following:
  - **Claude Code** (CLI) — reads config and calls Toggl API directly
  - **Claude Cowork** with Desktop Commander

---

Built by [MSApps](https://msapps.mobi) · Support: michal@msapps.mobi

## Usage

```
/toggl-time-tracker:timer <start | stop | status | report> [description or period]

# Examples:
/toggl-time-tracker:timer start writing proposal
/toggl-time-tracker:timer stop
/toggl-time-tracker:timer report this week
```
