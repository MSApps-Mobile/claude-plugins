# Ticket readiness checklist

| # | Item | Pass when |
|---|---|---|
| 1 | One change | The card asks for one behaviour change or one fix. |
| 2 | Outcome | A sentence says what is true after the change ("Users can …", "The API returns …"). |
| 3 | Acceptance criteria | 2–6 checkable bullets. Each can be verified by a test or by looking. |
| 4 | Where | Names the repo area: a page, endpoint, module, file or screen. |
| 5 | Out of scope | Says what not to touch, when it matters. |
| 6 | Allowed area | Does not need CI config, env files, secrets or credentials. |
| 7 | Size | Fits in one reviewable pull request. Split it if not. |
| 8 | No open questions | Nothing left that only the team can decide. |

## Template

```markdown
**Goal:** <one sentence — what is true after this ships>

**Context:** <why, and links to designs, issues or logs>

**Where:** <repo area — page / endpoint / module>

**Acceptance criteria**
- [ ] <checkable outcome>
- [ ] <checkable outcome>

**Out of scope:** <what to leave alone>

**Open questions:** <none — or the list; the card is not ready until this is empty>
```

## Verdicts

- **ready**: all 8 pass.
- **needs work**: some missing items can be filled from what is known. List them.
- **unclear**: needs a decision from the team. Name the decision.
