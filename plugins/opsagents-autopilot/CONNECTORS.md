# Connectors

The plugin bundles no MCP server and stores no credentials. It works through connectors the team adds in Claude.

| Connector | Required | Used by | Access needed |
|---|---|---|---|
| Trello | Yes | board-setup, ticket-writer, status, readiness agent | Read the AutoPilot board. Write only when a person approves it: creating a missing list in board-setup, or posting a drafted ticket in ticket-writer. |
| GitHub | No | status | Read pull request state for links found on cards. |

## Notes

- Give the Trello connector access to the **one board** AutoPilot works, not the whole workspace.
- The plugin never needs the credentials AutoPilot itself uses. Those are set up with OpsAgents AI during onboarding: a board-scoped Trello token and a repository-scoped GitHub App.
- If a connector is missing, the skills say which one and stop. They do not guess the board contents.
