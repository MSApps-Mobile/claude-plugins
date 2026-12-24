---
name: autopilot-ticket-writer
description: >
  Drafts a new Trello ticket, or reviews and tightens an existing one, so
  OpsAgents AutoPilot can pick it up instead of refusing it as unclear: one
  change, a clear outcome, acceptance criteria, scope limits and the repo
  area. Use whenever someone asks to write, improve, rewrite, check or split
  a ticket or card for AutoPilot, asks why AutoPilot refused a card, or runs
  /autopilot-ticket. Not for board columns (autopilot-board-setup) or
  progress reports (autopilot-status).
---

# AutoPilot ticket writer

AutoPilot refuses unclear cards and writes the reason on the card. A refused card costs a round trip. A clear card turns into one reviewable pull request. This skill writes the clear card.

## Tools

- **Trello connector** (optional): read a card, read its comments, and post a drafted card or an edit after approval.
- Without a connector, work from pasted text and return the ticket as Markdown.

## Workflow

1. **Get the input.** Take a rough idea, a pasted card, or a card link. For a refused card, read AutoPilot's comment first. The reason it gave is the first thing to fix.
2. **Score it** against [references/ticket-checklist.md](references/ticket-checklist.md). Mark each item pass / missing.
3. **Split if needed.** If the card asks for more than one independent change, propose separate cards. One ticket = one PR.
4. **Draft** with the template in the checklist. Keep the team's wording for the goal. Add only what is missing. Never invent a requirement: if something is unknown, put it under **Open questions**. A ticket with open questions is not ready.
5. **Show the draft** and the readiness verdict: *ready*, *needs work* (list the gaps) or *unclear* (say what only the team can answer).
6. **Write back only on a yes.** Posting to the board changes shared work. Then re-read the card and confirm what was saved.

## Good tickets avoid

- Asking for changes to CI configuration, env files or secrets. AutoPilot never touches those, so the card will be refused. Route that work to a person.
- "Fix everything in module X". Name the behaviour that is wrong.
- Pasting credentials or customer personal data into the card.
