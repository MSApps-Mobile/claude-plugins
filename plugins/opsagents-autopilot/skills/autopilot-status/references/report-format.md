# Status report format

## Classification

| Bucket | Card is |
|---|---|
| Queued | In To Do, with no refusal comment. |
| Refused | In To Do (or where it was left), and its latest AutoPilot comment explains why it could not take it. |
| In progress | In Doing. |
| Awaiting review | In Code Review. Show the PR link and its state when GitHub is connected: open / merged / closed, checks passing or failing. |
| In delivery | In Deploy Staging, QA or Deploy Prod. |
| Shipped | Moved to Done in the last 7 days. |

## Template

```markdown
## AutoPilot status — <board name> — <date>

| Queued | Refused | In progress | Awaiting review | In delivery | Shipped (7d) |
|---|---|---|---|---|---|
| n | n | n | n | n | n |

### Needs a human
1. Review: <card> — PR <link> — waiting <n> days
2. Fix ticket: <card> — refused: "<quoted reason>"

### Queue (top 5, in pick-up order)
- <card>

### Notes
- Ages measured as <days in column | days since last activity>.
- <any section marked UNMEASURED and why>
```
