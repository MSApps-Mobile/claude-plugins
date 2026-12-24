# kotlin-lsp

Real-time Kotlin code intelligence for Claude via kotlin-language-server.

## What it does

Gives Claude instant diagnostics, go-to-definition, find-references, and type information for `.kt` and `.kts` files. You do not have to build the project first, but the language server itself runs Gradle or Maven to resolve the classpath (see What runs on your machine).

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

This plugin is configuration only: it ships `.lsp.json`, this README, one SKILL.md, the manifest, an icon and a LICENSE, and no code of its own. It installs nothing; you install `kotlin-language-server` yourself (see Setup).

What the language server does, per its upstream source at commit [`6d9e61b`](https://github.com/fwcd/kotlin-language-server/tree/6d9e61b79d4631e75516def7ab7ff0d8b9310467) (the release you install may differ):

- **Runs your project's build tool** to find the classpath, when the server starts and when a build file changes (it can reuse a cached result). For a `build.gradle` or `build.gradle.kts` that is `gradlew` from that folder or a parent folder, else `gradle` on your PATH, with a temporary init script. For a `pom.xml` it is `mvn` on your PATH, else `mvnw` beside the POM. That runs the project's build scripts.
- **Runs classpath scripts**: an executable `kls-classpath` or `kotlinLspClasspath` script in the project, or a `classpath` script in your `kotlin-language-server` config folder (for example `~/.config/kotlin-language-server/`).
- **Writes files**: a cache database (`kls_database.db`) in `${CLAUDE_PLUGIN_DATA}/kotlin-lsp`, the folder `.lsp.json` names, if that folder exists. It also writes temporary files outside that folder (init scripts, dependency lists, compiler output, extracted or decompiled library sources). Gradle, Maven and your build scripts write wherever they are set to, including their caches (for example `~/.gradle`, `~/.m2`) and the project folder.
- **Can use the network**: Gradle or Maven may download dependencies and tools from the addresses the project names, and build scripts can make their own connections.
- **Credentials**: the plugin holds none and asks for none. Gradle or Maven use repository credentials that your project or your own settings already contain, and build scripts run with your user account's access.

### Open only projects you trust

Because the server runs the project's scripts, opening a Kotlin project with this plugin enabled can run that project's code on your machine. Before you open a repo you did not write or review, disable the plugin (`claude plugin disable kotlin-lsp@msapps-plugins`).

This is advice, not a safeguard. The plugin enforces nothing: it does not check where a repo came from, and it does not inspect `gradlew`, build files, classpath scripts or the Gradle wrapper download URL. The server can start before anyone sees a warning.

## SOSA Compliance

| Pillar       | Level |
|-------------|-------|
| Supervised  | No approval gate of its own: the server starts automatically and runs the project's build tool |
| Orchestrated | LSP protocol, automatic on file changes |
| Secured     | Not sandboxed. The plugin holds no credentials; project build scripts run with your access (see What runs on your machine) |
| Agents      | R=kotlin-code-intelligence, T=kotlin-language-server |

**Impact:** High (runs project code on your machine, with no approval gate) | **SOSA Level:** 1

## License

MIT
