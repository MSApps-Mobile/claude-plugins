# SOSA Methodology Reference

This describes the SOSA method, not what the plugin does. The plugin does only what its README says.

SOSA (Supervised, Orchestrated, Secured, Accountable) is a four-pillar methodology
for production-grade supervised AI operations, developed by MSApps Research.

## The Four Pillars

### Supervised
Every agent operates under a graduated supervision policy. Routine, low-impact
tasks execute autonomously while high-stakes actions require explicit human
approval. A person widens an agent's autonomy after reading its record; no
computed score does it.

### Orchestrated
Orchestration demands efficiency. Every token consumed by a bloated skill
description, a redundant MCP connector, or a duplicate plugin is a token
unavailable for actual work. Token budgets cascade from monthly to per-session.
Tasks are prioritized by urgency, business impact, and efficiency score.

### Secured
Security is a property of every layer. Each agent runs with scoped credentials,
zero-trust boundaries, and audit trails (target model; not verified by this repository). No hardcoded
secrets. External data treated as untrusted. Pinned MCP versions recommended.

### Accountable
Every agent action can be traced to a person who answers for it, and every agent
has one owner. Each agent is formally defined as A = (Role, Tools, Memory, Planning):
- Role: boundaries, success criteria, escalation triggers
- Tools: declared MCP tool manifest
- Memory: session transcript + cross-session persistence
- Planning: action selection policy, impact level, token budget

## Compliance Levels

| Level | Requirements |
|-------|-------------|
| Level 1 — Basic | Role spec, pinned dependencies, no hardcoded secrets |
| Level 2 — Standard | Level 1 + injection scanning, audit logging, token efficiency |
| Level 3 — Full | Level 2 + approval gates, Plan-Act-Verify, autonomy widened only by a person |

## Execution Model: Plan → Act → Verify → Optimize

1. Plan: Decompose objectives, assess resource costs, allocate token budget
2. Act: Execute with logging, escalate high-impact actions
3. Verify: Evaluate outcomes against success criteria, measure efficiency
4. Optimize: Feed findings back — reduce budgets for efficient agents, rewrite
   prompts for wasteful ones, log failure patterns to prevent recurrence

Full spec: https://github.com/MSApps-Mobile/claude-plugins/blob/main/docs/SOSA.md
