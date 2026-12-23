# Connectors

## Required

- **Health Vietnam Remote MCP (`https://healthvietnam.com/mcp`)** — configured in `.claude-plugin/plugin.json` (`mcpServers.health-vietnam`, Streamable HTTP). Zero-auth, read-only server exposing 12 clinical tools (`recommend_clinical_tools`, `calculate_health_metric`, `get_clinical_methodology`, `search_medical_guides`, `search_medical_hubs`, `get_health_quiz_methodology`, `search_medical_directory`, `get_medical_knowledge_graph`, and related lookups). No API key, account, or environment variables are needed.

## Optional

- **Static Discovery & OpenAPI Fallback** — if an environment blocks MCP transport, inspect `https://healthvietnam.com/llms.txt`, `https://healthvietnam.com/openapi.json`, or `https://healthvietnam.com/.well-known/agent-card.json` read-only.

## Data Handling & Privacy

- All endpoints are strictly read-only and **Zero-PHI**: never transmit patient names, national IDs, phone numbers, exact dates of birth, or raw medical records.
- Clinical guidance is educational reference only and never replaces licensed clinician evaluation.
