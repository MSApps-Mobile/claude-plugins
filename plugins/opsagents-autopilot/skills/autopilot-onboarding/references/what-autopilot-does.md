# What AutoPilot does

AutoPilot is an AI developer that works a Trello board and hands every ticket back as a pull request for people to review.

## The five steps

1. **Read**: takes the top card in To Do.
2. **Plan**: reads the repository first, then plans the change.
3. **Build**: builds on its own branch.
4. **PR**: opens one pull request for the ticket.
5. **Advance**: moves the card to Code Review and writes what it did.

## It does

- One ticket at a time.
- Reads the repository before changing it.
- One pull request per ticket.
- Refuses unclear cards and says why on the card.
- Writes back what it did.
- Runs on a set schedule, or not at all.
- Ships to production on its own, or waits for an approver. The client chooses.

## It never

- Pushes straight to the default branch.
- Touches CI config, env files or secrets.
- Commits credentials.
- Goes over the per-run file-change limit.
- Approves its own work.

## A team brings

- A Trello board with **To Do** and **Code Review** columns.
- A repository, and a branch prefix AutoPilot may push to.
- Optionally, one person who approves production releases.

## Control

AutoPilot can be paused or stopped from the board. Every board has a hard daily spend cap that the client sets.
