# Board layout for AutoPilot

| Order | Column | Need | Purpose |
|---|---|---|---|
| 1 | To Do | Required | Intake. AutoPilot takes the top card. Order the column by priority. |
| 2 | Doing | Recommended | Shows the card AutoPilot is working right now. |
| 3 | Code Review | Required | AutoPilot hands each ticket back here with its pull request link and a comment. |
| 4 | Deploy Staging | Optional | Used when releases go through AutoPilot. |
| 5 | QA | Recommended | Human or automated testing after review. |
| 6 | Deploy Prod | Optional | Releases to production. Either automatic or waiting for a named approver, as the client chooses. |
| 7 | Done | Recommended | Finished work. |

## Conventions

- One card = one ticket = one pull request. Split epics before they reach To Do.
- AutoPilot works one ticket at a time.
- A refused card stays where it is, with a comment saying why. Fix the card and it is picked up again.
- An "info" card or the board description should name the repository and the branch prefix AutoPilot may push to.
