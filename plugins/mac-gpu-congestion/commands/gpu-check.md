---
description: Measure GPU load on this Apple Silicon Mac, find what is causing it, and relieve it safely
argument-hint: "[symptom, e.g. 'video call is laggy']"
---

Use the `mac-gpu-congestion` skill. The user's symptom: $ARGUMENTS

Measure first (`gpu-sample.sh` and `gpu-suspects.sh`), attribute the load, then propose relief least-destructive-first. Measuring is the only thing done without asking: every step that quits an app, kills a process, changes a setting, clears a cache or restarts WindowServer waits for the user's yes. Re-measure afterwards.
