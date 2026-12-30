# OpsAgents AutoPilot — Claude plugin

AutoPilot is an AI developer that works a Trello board. It takes the top card in **To Do**, reads the repository, plans, builds on its own branch, opens **one pull request per ticket**, and moves the card to **Code Review** with a comment saying what it did. Every change is reviewed before it merges.

This plugin is the customer-side companion. It helps a team get a board ready for AutoPilot, write tickets it can pick up, see where work stands, and answer the onboarding and security questions a team asks before switching it on.

The plugin contains **no AutoPilot runner logic**. The runner is operated by OpsAgents AI. Nothing here builds code, opens pull requests or moves cards on its own.

## How AutoPilot works

| Step | What happens |
|---|---|
| 1. Read | Takes the top card in To Do. |
| 2. Plan | Reads the repository first and plans the change. |
| 3. Build | Builds on its own branch. |
| 4. PR | Opens one pull request for the ticket. |
| 5. Advance | Moves the card to Code Review and comments what it did. |

**It never:** pushes straight to the default branch · touches CI config, env files or secrets · commits credentials · exceeds the per-run file-change limit · approves its own work.

Unclear cards are refused, with the reason written on the card. AutoPilot runs on a set schedule or not at all, and it can be paused or stopped from the board. Shipping to production happens on its own or waits for an approver. The client chooses which.

## What is in the plugin

| Kind | Name | Use it to |
|---|---|---|
| Skill | `autopilot-board-setup` | Check a Trello board for the columns AutoPilot needs and propose the missing ones. It asks before creating anything. |
| Skill | `autopilot-ticket-writer` | Draft or tighten a ticket so AutoPilot picks it up instead of refusing it as unclear. |
| Skill | `autopilot-status` | Get a read-only report of what AutoPilot has in To Do, Doing and Code Review, and what it refused. |
| Skill | `autopilot-onboarding` | Answer "what do we need?", "is it safe?" and "how do we start?". |
| Command | `/autopilot-setup` | Runs the board check. |
| Command | `/autopilot-ticket` | Drafts or reviews a ticket. |
| Command | `/autopilot-status` | Reports board status. |
| Agent | `ticket-readiness-reviewer` | Grades a batch of To Do cards ready / needs work / unclear. It only reads. |

## Setup

1. Add the marketplace: **Settings → Plugins → Marketplaces → Add →** `MSApps-Mobile/claude-plugins`, then install **opsagents-autopilot**. In Claude Code: `/plugin install opsagents-autopilot --marketplace MSApps-Mobile/claude-plugins`.
2. Connect a **Trello** connector with access to the board AutoPilot will work. See [CONNECTORS.md](CONNECTORS.md).
3. Optional: connect **GitHub** so the status report can show pull request state.

No API keys go into the plugin. It reads through the connectors the team already uses.

## SOSA

SOSA = **Supervised, Orchestrated, Secured, Accountable**.

- **Supervised:** a person approves every list the setup skill would create. Nothing is posted to a card without a yes.
- **Orchestrated:** each skill runs plan → act → verify and ends with a readback.
- **Secured:** no credentials, no MCP server, read-only by default, least-privilege connectors.
- **Accountable:** every write is reported back with what changed and where.

## Getting AutoPilot itself

AutoPilot is set up with each team on a walkthrough call. Pricing is a quote on request. Every board has a hard daily spend cap that the client sets. Book a 20-minute walkthrough at [opsagents.agency/products/autopilot](https://opsagents.agency/products/autopilot) or write to hello@opsagents.agency.

## License

MIT
