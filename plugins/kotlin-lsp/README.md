# kotlin-lsp

Real-time Kotlin code intelligence for Claude via kotlin-language-server.

## What it does

Gives Claude instant diagnostics, go-to-definition, find-references, and type information for `.kt` and `.kts` files — no build step required.

## Setup

1. **Install kotlin-language-server**:
   ```bash
   brew install kotlin-language-server
   ```
   Or via [SDKMAN](https://sdkman.io/) (`sdk install kls`) or [GitHub releases](https://github.com/fwcd/kotlin-language-server/releases).

2. **Verify** it works:
   ```bash
   kotlin-language-server --version
   ```

3. **Install the plugin**:
   ```
   claude plugin install kotlin-lsp@msapps-plugins
   ```

## What runs on your machine

This plugin is configuration only: it ships `.lsp.json`, this README, one SKILL.md and the manifest, and no code of its own. It installs nothing; you install `kotlin-language-server` yourself (see Setup). What the language server does once Claude starts it:

- **Writes its index** (`kls_database.db`) under the plugin data folder, `${CLAUDE_PLUGIN_DATA}/kotlin-lsp`, as set in `.lsp.json`.
- **Runs your project's build tool** to find the classpath: the project's Gradle wrapper (`gradlew`, or `gradle` on your PATH) with a temporary init script, or Maven for a `pom.xml`. That runs the project's build scripts.
- **Can use the network**: on first launch Gradle or Maven may download the project's dependencies from the repositories the project names, into their usual caches (for example `~/.gradle`, `~/.m2`).
- **Credentials**: the plugin holds none and asks for none. Gradle or Maven use whatever repository credentials your project or your own Gradle/Maven settings already contain.

### Open only projects you trust

Because the server runs the project's build scripts, opening a Kotlin project with this plugin enabled runs that project's Gradle or Maven code on your machine. Do not enable it while working in a repo you did not write or review.

## SOSA Compliance

| Pillar       | Level |
|-------------|-------|
| Supervised  | Fully autonomous — code analysis; runs the project's build tool to resolve dependencies |
| Orchestrated | LSP protocol, automatic on file changes |
| Secured     | Plugin holds no credentials; the server writes its index under the plugin data folder, and Gradle/Maven may download dependencies (see What runs on your machine) |
| Agents      | R=kotlin-code-intelligence, T=kotlin-language-server |

**Impact:** Low | **SOSA Level:** 1

## License

MIT
