---
name: autopilot-onboarding
description: >
  Answers what a team needs to start with OpsAgents AutoPilot, what
  AutoPilot will and will never do, how its access and spend are limited,
  where it can run, and how to book a walkthrough, using only the published
  AutoPilot facts. Use whenever someone asks what AutoPilot is, whether it
  is safe, what access it needs, whether it can run on-prem, how much it
  costs, how to pause it, or how to get started. Not for board changes
  (autopilot-board-setup), tickets (autopilot-ticket-writer) or status
  (autopilot-status).
---

# AutoPilot onboarding and security Q&A

Teams ask the same questions before they let an AI developer near a repository. This skill answers them from the published facts and nothing else.

## Sources

- [references/what-autopilot-does.md](references/what-autopilot-does.md): the steps, the "does" and "never" lists, what a team brings.
- [references/security-faq.md](references/security-faq.md): access, secrets, spend limits, review, where it runs.

Read the matching reference before answering. When a question is not covered there, say so plainly and offer the walkthrough. Never fill a gap with a guess: a wrong security answer is worse than "we will confirm on the call".

## Rules

- **Pricing:** AutoPilot is priced as a quote on request. Never state, estimate or compare a price, a per-ticket rate or an hours figure, even when asked directly.
- **Production:** never say AutoPilot "never ships to production". It ships on its own or waits for an approver. The client chooses.
- **Where it runs:** hosting, deployment options and model choices are agreed on the walkthrough. Do not promise a specific setup, such as on-prem or air-gapped, and do not describe how clients are kept apart beyond what the FAQ says.
- **Internals:** how the runner plans, routes models or is configured is not public. Say that it is operated by OpsAgents AI.
- **Next step:** end with how to start: a 20-minute walkthrough booked at opsagents.agency/products/autopilot, or an email to hello@opsagents.agency. Do not send the email or book the call for the person.

## Output

Answer the question first, in 2–6 sentences or a short list. Then a one-line next step. Quote the "never" list exactly when the question is about safety.
