# Security FAQ

**What access does AutoPilot get?**
A Trello token scoped to the one board it works, and a GitHub App installed on the chosen repository only, with permission to write code on branches and open pull requests. It gets nothing wider.

**Where are credentials kept?**
Never in configuration files, and never committed to the repository.

**Is each client isolated?**
Yes. Each client's runs are isolated from every other client's.

**Can it merge or approve its own work?**
No. AutoPilot never approves its own work, and it never pushes straight to the default branch. Every change arrives as a pull request.

**What stops a bad change?**
A verification gate that fails closed: if a check cannot prove the work, it does not pass. Destructive operations are on a denylist. Each run has a file-change limit.

**What stops runaway spend?**
Every board has a hard daily spend cap set by the client. When the cap is reached, AutoPilot stops.

**How is the work recorded?**
Every run writes back to its card, and outcomes are kept in a ledger. A team can see what was done and why.

**How does it start?**
Onboarding is a gate, not a form. The first run is supervised by an OpsAgents AI operator.

**Can it run on our own infrastructure?**
Cloud-hosted and on-prem options are both available. The exact shape is agreed on the walkthrough. A fully air-gapped setup is not offered.

**Which AI model does it use?**
The cloud-hosted option works with any model. Model choices for on-prem are agreed on the walkthrough.

**What does it cost?**
Quote on request. Book the walkthrough.
