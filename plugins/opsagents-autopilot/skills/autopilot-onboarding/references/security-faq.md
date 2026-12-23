# Security FAQ

**What access does AutoPilot get?**
A Trello token scoped to the one board it works, and a GitHub App installed on the chosen repository only, with the permissions needed to push work branches and open pull requests. Branch protection on the default branch is recommended as well.

**Where are credentials kept?**
Never in configuration files, and never committed to the repository.

**Where does AutoPilot run, and how are clients kept apart?**
Hosting and separation between clients are agreed on the walkthrough.

**Can it merge or approve its own work?**
No. AutoPilot never approves its own work, and by design it never pushes straight to the default branch: every change arrives as a pull request. Branch protection makes that enforced by GitHub, not just by AutoPilot's behavior.

**What stops a bad change?**
Every change is one small pull request per ticket, and it lands only after review. AutoPilot never touches CI configuration, environment files or secrets, never commits anything that looks like a credential, and never exceeds its per-run limit on files changed.

**What stops runaway spend?**
Every board has a hard daily spend cap set by the client. When the cap is reached, AutoPilot stops.

**How is the work recorded?**
Every run writes back to its card, so the board stays the record. A team can see what was done and why.

**How does it start?**
With a walkthrough. AutoPilot runs on a schedule the client sets, or not at all, and production releases either ship on their own or wait for an approver: the client chooses.

**Can it run on our own infrastructure?**
Deployment options are agreed on the walkthrough.

**Which AI model does it use?**
Model choices are agreed on the walkthrough.

**What does it cost?**
Quote on request. Book the walkthrough.
