# Health Vietnam Plugin for Claude Code & Cowork

Evidence-based clinical reference, lab interpretation, 60 client-side/MCP clinical calculators, 52 specialty health quizzes, and Vietnam's 134,700+ medical & BHYT facility directory — accessible via [Health Vietnam's Remote MCP server](https://healthvietnam.com/mcp) with zero authentication and zero PHI retention.

> **Educational Reference Only:** Health Vietnam provides informational reference content and transparent clinical formulas. It is **not** a medical device and never replaces diagnosis, triage, or prescribing by a licensed clinician.

---

## Capabilities

- **60 Validated Clinical Calculators (`60/60` via MCP):** BMI, eGFR, CHA₂DS₂-VA, Centor, CURB-65, ASCVD risk, pregnancy milestones, renal/hepatic dose helpers, herb-drug interaction checks, and more.
- **52 Evidence-Based Health Quizzes (28 Specialties):** Read-only methodology lookups and risk awareness frameworks.
- **134,700+ Vietnam Medical & 5,900+ BHYT Facilities:** Search hospitals, clinics, and primary care registration points.
- **Multilingual Medical Library:** Evidence-backed guides across English, Vietnamese, Simplified Chinese, Thai, Indonesian, Lao, Khmer, and Burmese (15-language public directory).

---

## Requirements & Connectors

- **Connector:** Configured automatically via `mcpServers.health-vietnam` in `.claude-plugin/plugin.json` (`https://healthvietnam.com/mcp`, Streamable HTTP) — see [connector reference](skills/medical-qa-research/references/connectors.md).
- **Credentials / Env Vars:** **None required** (public read-only server, zero API keys, zero OAuth tokens, zero `.env` files).
- **Source Documentation:** [github.com/healthvietnam/healthvietnam.com](https://github.com/healthvietnam/healthvietnam.com)

## What This Plugin Will Never Do

- Will never request, store, transmit, or log Protected Health Information (PHI) or personal identifiers.
- Will never diagnose conditions, prescribe medications, modify patient records, or write to remote servers.
- Will never bypass emergency escalation when red-flag symptoms are present.

---

## SOSA™ Compliance

- **Supervised:** Impact Level **Low** (read-only educational lookups); requires explicit user confirmation before any follow-up action and escalates immediately on clinical red flags (`115` / `911`).
- **Orchestrated:** Declares `mcpServers` inside `.claude-plugin/plugin.json`, follows **Plan → Act → Verify**, keeps `SKILL.md` concise, and returns structured Markdown citations.
- **Secured:** Zero credentials or `.env` files; treats all user/external inputs as untrusted and sanitizes queries to anonymous parameters before transport.
- **Agents (RTMP):** Defines Role (`medical-qa-research`), Tools (12 read-only MCP endpoints), Memory posture (stateless/Zero-PHI, no local state mutation), and step-by-step Planning workflow.

---

## License

Content & documentation under [CC-BY-4.0](LICENSE) — attribution to [Health Vietnam](https://healthvietnam.com).
