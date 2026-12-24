# mac-gpu-congestion — maintainer notes

Notes for whoever changes this plugin. User-facing docs are in `README.md`; the skill itself is
`skills/mac-gpu-congestion/SKILL.md`.

## Layout

- `skills/mac-gpu-congestion/SKILL.md`: measure, attribute, relieve, verify. Step 2 holds the
  verdict tables.
- `skills/mac-gpu-congestion/references/relief-playbook.md`: per-app relief, the memory-pressure
  path, displays, the Metal cache, WindowServer, escalation.
- `skills/mac-gpu-congestion/scripts/gpu-sample.sh`: GPU utilization, GPU memory and the unified
  memory context, read from `ioreg`, `vm_stat` and `sysctl vm.swapusage`. No sudo.
- `skills/mac-gpu-congestion/scripts/gpu-suspects.sh`: GPU client processes, displays, Metal
  cache size.
- `tests/gpu-sample.test.sh`: runs the real sampler against stubbed `ioreg`, `vm_stat`, `sysctl`
  and `sleep`, so it passes on Linux CI runners too. CI runs every `tests/*.test.sh` on
  ubuntu-latest and macos-latest.

## Rules to keep when editing

- **Step 2 reads only what the sampler prints.** If you rename or drop a line in
  `gpu-sample.sh` (`truly free RAM`, `reclaimable`, `swap pressure`, `swap change`, `device util`,
  `allocated`), update the Step 2 tables, the report template and the test in the same change.
- **One confirmation rule, stated the same everywhere.** Measuring is the only thing done without
  asking; every relief step that quits an app, kills a process, changes a setting, clears a cache
  or restarts WindowServer waits for the user's yes. README (bullet and Safety), the command file,
  SKILL.md (Step 4 and Hard gates) and the playbook all say this. Change them together.
- **Compare awk numbers as numbers.** A field changed by `gsub` or `sub` is a string, so
  `"0.00" > 0` is true as text. Add `+ 0` before comparing (this crashed the sampler on a Mac with
  no swap in use).
- **No `author.email`** in `plugin.json` or the marketplace entry; `supportUrl` is the contact.
- **No version bumps by hand** in a PR; the release workflow bumps versions.

## Test locally

```bash
bash plugins/mac-gpu-congestion/tests/gpu-sample.test.sh
claude plugin validate plugins/mac-gpu-congestion --strict
```
