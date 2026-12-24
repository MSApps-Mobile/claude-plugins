---
name: autopilot-board-setup
description: >
  Checks a Trello board for the columns OpsAgents AutoPilot needs (To Do and
  Code Review at minimum, plus the optional delivery columns), lists what is
  missing, and creates the missing lists only after a person approves. Use
  whenever someone asks to set up, prepare, check or fix a board for
  AutoPilot, asks "is this board ready for AutoPilot", or runs
  /autopilot-setup. Not for writing tickets (autopilot-ticket-writer) or
  reporting progress (autopilot-status).
---

# AutoPilot board setup

AutoPilot reads the top card in **To Do** and hands its work back in **Code Review**. A board without those two columns cannot be worked. This skill checks the board and closes the gap with as few changes as possible.

## Tools

- The team's **Trello connector**: list boards, read lists, create a list.
- No other tools. If no Trello connector is connected, say so, point to [CONNECTORS.md](../../CONNECTORS.md), and stop.

## Workflow

1. **Find the board.** Ask which board AutoPilot will work, or take the name or link given. Read its open lists.
2. **Compare** against [references/board-layout.md](references/board-layout.md):
   - Required: To Do, Code Review.
   - Recommended: Doing, QA, Done.
   - Optional, only when the team ships through AutoPilot: Deploy Staging, Deploy Prod.
   Match names loosely ("Todo" and "To-Do" count as To Do). A backlog list is not intake; do not treat it as To Do. If a near-match exists, report it rather than creating a duplicate; renaming is left to the team.
3. **Report** a table: column · status (present / missing / near-match) · proposed action.
4. **Ask once** before any write. Name each list to create, and where it goes. Creating lists changes a shared board, which is why it waits for a yes.
5. **Act** on the approved items only. Create the lists in workflow order.
6. **Verify.** Re-read the lists and show the final order. Report any action that failed, with the error.

## Also check, and report (no writes)

- More than one list that looks like To Do. AutoPilot needs one clear intake column.
- A **pause** convention. The team can pause AutoPilot from the board. During onboarding OpsAgents AI agrees on the exact signal with the team. Note whether the board already has a place for it.
- Cards already in To Do. Suggest running `/autopilot-ticket` or the readiness agent over them.

## Never

- Delete, archive, move or rename anything without approval.
- Change board membership, permissions or power-ups.
- Claim that AutoPilot is running. This skill only prepares the board.
