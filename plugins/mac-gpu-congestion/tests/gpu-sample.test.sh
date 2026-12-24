#!/bin/bash
# gpu-sample.test.sh — scripts/gpu-sample.sh against stubbed macOS tools.
#
# ioreg, vm_stat, sysctl and sleep are replaced by stubs on PATH, so the test is hermetic: it does not
# depend on this machine's swap or GPU state, and it runs on Linux CI runners that have none of those
# tools. Each case runs the REAL scripts/gpu-sample.sh:
#
#   KNOWN-POSITIVE  zero swap in use (vm.swapusage total = 0.00M) exits 0 with no awk "division by zero"
#                   and reports "swap pressure : none" (card FyPMGAGZ: it used to crash here, exit 2)
#   KNOWN-POSITIVE  swap at 97% of its ceiling prints the CRITICAL swap-pressure line
#   KNOWN-POSITIVE  swap used rising by more than 100 MB during the window prints "swap growing"
#   KNOWN-POSITIVE  the low-free / high-reclaimable Mac (0.09 GB free, 4.90 GB reclaimable) prints both
#                   values in GB, the figures SKILL.md Step 2 reads
#   KNOWN-NEGATIVE  a non-numeric interval ("1x") never reaches sleep: the script warns, uses 1, exits 0
#
# GPU_SAMPLE_SH overrides the script under test (used to prove the zero-swap case fails on the old one).
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${GPU_SAMPLE_SH:-$HERE/../skills/mac-gpu-congestion/scripts/gpu-sample.sh}"
[ -f "$SCRIPT" ] || { echo "FAIL: $SCRIPT not found"; exit 1; }

FX="$(mktemp -d "${TMPDIR:-/tmp}/gpu-sample-test.XXXXXX")" || exit 1
trap 'rm -rf "$FX"' EXIT
BIN="$FX/bin"
mkdir -p "$BIN"

NOK=0; FAILN=0
ok(){ NOK=$((NOK+1)); echo "ok   - $1"; }
bad(){ FAILN=$((FAILN+1)); echo "FAIL - $1"; }

cat > "$BIN/ioreg" <<'EOF'
#!/bin/bash
echo '  | "PerformanceStatistics" = {"Device Utilization %"=12,"Renderer Utilization %"=10,"Tiler Utilization %"=3,"Alloc system memory"=1073741824,"In use system memory"=536870912}'
EOF

# 16384-byte pages: 5898 free = 0.09 GB, 300000 + 21126 inactive + speculative = 4.90 GB.
cat > "$BIN/vm_stat" <<'EOF'
#!/bin/bash
cat <<'VM'
Mach Virtual Memory Statistics: (page size of 16384 bytes)
Pages free:                                5898.
Pages active:                            400000.
Pages inactive:                          300000.
Pages speculative:                        21126.
Pages occupied by compressor:            100000.
VM
EOF

# sysctl prints the lines of $SWAP_FIXTURE in turn, one per call, repeating the last one.
cat > "$BIN/sysctl" <<'EOF'
#!/bin/bash
[ "$*" = "-n vm.swapusage" ] || exit 1
n=$(cat "$SWAP_COUNTER" 2>/dev/null || echo 0)
n=$((n + 1)); echo "$n" > "$SWAP_COUNTER"
lines=$(wc -l < "$SWAP_FIXTURE")
[ "$n" -gt "$lines" ] && n=$lines
sed -n "${n}p" "$SWAP_FIXTURE"
EOF

# sleep records its argument and returns at once.
cat > "$BIN/sleep" <<'EOF'
#!/bin/bash
echo "$*" >> "$SLEEP_LOG"
EOF
chmod +x "$BIN"/*

run() {  # $1 = swap fixture text (one line per sysctl call); rest = gpu-sample.sh args
  printf '%s\n' "$1" > "$FX/swap"
  shift
  rm -f "$FX/counter" "$FX/sleep.log"
  OUT=$(PATH="$BIN:$PATH" SWAP_FIXTURE="$FX/swap" SWAP_COUNTER="$FX/counter" SLEEP_LOG="$FX/sleep.log" \
        bash "$SCRIPT" "$@" 2>&1)
  RC=$?
}

# 1. Zero swap in use: the crash this card fixed.
run "total = 0.00M  used = 0.00M  free = 0.00M  (encrypted)" 2 1
if [ "$RC" -eq 0 ]; then ok "zero swap: exit 0"; else bad "zero swap: exit $RC"; echo "$OUT"; fi
if echo "$OUT" | grep -q "division by zero"; then bad "zero swap: awk division by zero"; else ok "zero swap: no division by zero"; fi
if echo "$OUT" | grep -q "swap pressure      : none (no swap in use)"; then ok "zero swap: reported as none"; else bad "zero swap: no 'swap pressure : none' line"; fi

# 2. Swap near its ceiling.
run "total = 30720.00M  used = 29838.12M  free = 881.88M  (encrypted)" 2 1
if [ "$RC" -eq 0 ]; then ok "97% swap: exit 0"; else bad "97% swap: exit $RC"; fi
if echo "$OUT" | grep -q "swap pressure      : 97% of ceiling   <-- CRITICAL"; then ok "97% swap: CRITICAL line"; else bad "97% swap: no CRITICAL line"; echo "$OUT"; fi
if echo "$OUT" | grep -q "swap change        : +0 MB over the window   (not growing)"; then ok "97% swap: stable swap reads not growing"; else bad "97% swap: no 'not growing' line"; fi

# 3. Swap grows by 512 MB between the first and the last reading.
run "total = 4096.00M  used = 1024.00M  free = 3072.00M  (encrypted)
total = 4096.00M  used = 1536.00M  free = 2560.00M  (encrypted)" 2 1
if echo "$OUT" | grep -q "swap change        : +512 MB over the window   <-- swap growing"; then ok "growing swap: flagged"; else bad "growing swap: not flagged"; echo "$OUT"; fi

# 4. The values Step 2 reads, in GB.
if echo "$OUT" | grep -q "truly free RAM     : 0.09 GB"; then ok "truly free RAM printed in GB"; else bad "truly free RAM line"; fi
if echo "$OUT" | grep -q "reclaimable        : 4.90 GB"; then ok "reclaimable printed in GB"; else bad "reclaimable line"; fi

# 5. A non-numeric interval falls back to 1 and never reaches sleep.
run "total = 0.00M  used = 0.00M  free = 0.00M  (encrypted)" 2 1x
if [ "$RC" -eq 0 ]; then ok "interval 1x: exit 0"; else bad "interval 1x: exit $RC"; fi
if echo "$OUT" | grep -q "WARN: interval '1x' is not a positive number; using 1"; then ok "interval 1x: warned"; else bad "interval 1x: no warning"; fi
if grep -q "1x" "$FX/sleep.log" 2>/dev/null; then bad "interval 1x: reached sleep"; else ok "interval 1x: sleep never saw it"; fi

echo "$NOK passed, $FAILN failed"
[ "$FAILN" -eq 0 ]
