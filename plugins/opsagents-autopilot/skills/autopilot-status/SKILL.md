---
name: autopilot-status
description: >
  Produces a read-only status report of an OpsAgents AutoPilot Trello board:
  what is queued in To Do, what is in progress, which pull requests wait in
  Code Review and for how long, which cards AutoPilot refused and why, and
  what shipped recently. Use whenever someone asks what AutoPilot is doing,
  for an AutoPilot status, standup, digest or summary, which PRs are waiting
  for review, or runs /autopilot-status. Never changes the board. Not for
  setup (autopilot-board-setup) or ticket writing (autopilot-ticket-writer).
---

# AutoPilot status

A read-only snapshot of the board so the team knows what needs a human next: usually reviews waiting in Code Review and refused cards waiting for a fix.

## Tools

- **Trello connector**: read lists, cards, comments and dates. Read only.
- **GitHub connector** (optional): read the state of pull requests linked from cards.
- Missing Trello connector: say so, point to [CONNECTORS.md](../../CONNECTORS.md), and stop. Never estimate the board from memory.

## Workflow

1. **Read** the board's lists and the open cards in each. Read the latest comments on cards in To Do and Code Review.
2. **Classify** each card using [references/report-format.md](references/report-format.md).
3. **Report** in that format. Put counts first, then the "needs a human" list.
4. **Verify the numbers.** Each count must equal the number of cards read for that bucket, and any list shown must not exceed its count. If a read failed, mark that section **UNMEASURED**. Never write 0 for a section that was not read.

## Rules

- This skill never moves, edits, comments on or archives anything, even if asked in the same breath. Hand any change back to the person or to the other skills.
- Report ages as days since the card entered its column, when the connector exposes that, otherwise as days since last activity. Say which one was used.
- Quote AutoPilot's refusal reason from the card comment. Do not reword it.
- No spend or pricing figures. Spend caps are set and watched with OpsAgents AI.
