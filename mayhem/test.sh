#!/usr/bin/env bash
#
# mayhem/test.sh — RUN this repo's OWN functional test suite (already built by mayhem/build.sh).
# exit 0 = pass. EDIT per repo. PATCH-grade oracle: after an agent patches the source, the grader
# rebuilds (build.sh) then runs this. DELETE this file if the repo has no meaningful tests.
#
# IMPORTANT:
#  * Must assert BEHAVIOR/OUTPUT, not just exit status. The oracle has to check asserted values /
#    golden-output diffs / known-answer results — so a PATCH that "fixes" a bug by making the program
#    exit(0) (or any no-op) FAILS here. Running inputs and checking only "exit 0 / didn't crash" is
#    NOT a functional test (it's trivially reward-hackable) — use the project's real assertion suite.
#  * Do NOT build here — mayhem/build.sh already compiled the test suite (with the project's normal
#    flags). This script only RUNS the pre-built tests and reports counts. If the test runner is
#    missing, that's a build.sh bug — fail loudly rather than silently rebuilding.
#  * REQUIRED OUTPUT — a CTRF (https://ctrf.io) summary so Mayhem/the PATCH grader reads the counts:
#      - writes a CTRF JSON report to ${CTRF_REPORT:-$SRC/ctrf-report.json}, and
#      - prints a one-line `CTRF {...}` marker to stdout (same JSON, compact).
#    Only `results.summary` (with tests/passed/failed/pending/skipped/other) is required.
#    Use the emit_ctrf helper below; it computes tests = passed+failed+skipped and sets the exit
#    code (0 iff failed==0). Map your framework's output to passed/failed/skipped.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"   # build parallelism; env-overridable, falls back to nproc (use -j"$MAYHEM_JOBS")
cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

TOUT="$SRC/mayhem/build/test"
passed=0; failed=0; skipped=0

# --- 1) upstream's own tests (built by build.sh from mayhem/upstream-tests.txt) --------------------------------
# They expect a cwd holding `mldb -> repo` (fixture paths like mldb/vfs/testing/...) and a writable `tmp/`, `lib/date_timezone_spec.csv`, plus the
# BIN/TMP variables upstream's test runner sets, with the lz4cli and zstd command-line tools in BIN.
WORK=$(mktemp -d "${TMPDIR:-/tmp}/mldb-ut.XXXXXX"); trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/tmp" "$WORK/bin" "$WORK/lib"; ln -s "$SRC" "$WORK/mldb"
cp "$SRC/types/date_timezone_spec.csv" "$WORK/lib/"   # LocalDate looks for lib/date_timezone_spec.csv in the cwd
for tool in lz4 zstd; do
  command -v "$tool" >/dev/null || { echo "missing $tool command-line tool (needed by upstream's vfs tests)" >&2; failed=$((failed + 1)); }
done
ln -sf "$(command -v lz4 || echo /bin/false)" "$WORK/bin/lz4cli"; ln -sf "$(command -v zstd || echo /bin/false)" "$WORK/bin/zstd"
export BIN="$WORK/bin" TMP="$WORK/tmp" USER="${USER:-$(id -un)}"

# Boost.Test (--report_level=short) prints "N test cases out of M passed"; Catch2 prints "All tests passed (A assertions
# in N test cases)" or "test cases: M | N passed | F failed".
while read -r src args; do
  case "$src" in ''|'#'*) continue ;; esac
  name=$(echo "${src%_test.cc}" | tr / _); bin="$TOUT/ut/$name"
  if [ ! -x "$bin" ]; then echo "FAIL $src: $bin missing (mayhem/build.sh did not build it)"; failed=$((failed + 1)); continue; fi
  set --; [ -n "$args" ] && set -- --run_test="$args"
  if grep -q catch2 "$SRC/$src"; then out=$(cd "$WORK" && timeout 300 "$bin" 2>&1 </dev/null); rc=$?
  else out=$(cd "$WORK" && timeout 300 "$bin" --report_level=short "$@" 2>&1 </dev/null); rc=$?; fi
  p=0; f=0
  if line=$(printf '%s\n' "$out" | grep -aE '[0-9,]+ test cases? out of [0-9,]+ passed' | tail -1) && [ -n "$line" ]; then
    # "N test cases out of M passed", plus "... failed" (aborted ones are counted in it) and "... skipped" lines when present
    p=$(echo "$line" | sed -E 's/^ *([0-9,]+) test case.*/\1/; s/,//g')
    fl=$(printf '%s\n' "$out" | grep -aE '[0-9,]+ test cases? out of [0-9,]+ failed' | tail -1 | sed -E 's/^ *([0-9,]+) test case.*/\1/; s/,//g'); f=${fl:-0}
    sl=$(printf '%s\n' "$out" | grep -aE '[0-9,]+ test cases? out of [0-9,]+ skipped' | tail -1 | sed -E 's/^ *([0-9,]+) test case.*/\1/; s/,//g'); skipped=$((skipped + ${sl:-0}))
  elif line=$(printf '%s\n' "$out" | grep -aE 'All tests passed \(.* in [0-9,]+ test cases?\)' | tail -1) && [ -n "$line" ]; then
    p=$(echo "$line" | sed -E 's/.* in ([0-9,]+) test case.*/\1/; s/,//g')
  elif line=$(printf '%s\n' "$out" | grep -aE 'test cases: *[0-9,]+ \|' | tail -1) && [ -n "$line" ]; then
    t=$(echo "$line" | sed -E 's/test cases: *([0-9,]+) .*/\1/; s/,//g'); p=$(echo "$line" | sed -E 's/.*\| *([0-9,]+) passed.*/\1/; s/,//g'); f=$((t - p))
  else f=1; fi
  # a runner that exited non-zero with no failed case counted (crash, abort) is a failure too
  [ "$rc" -eq 0 ] || [ "$f" -gt 0 ] || f=1
  [ "$p" -gt 0 ] || [ "$f" -gt 0 ] || f=1
  if [ "$f" -gt 0 ]; then echo "FAIL $src: $p passed, $f failed (rc=$rc)"; printf '%s\n' "$out" | tail -25; else echo "PASS $src: $p test cases"; fi
  passed=$((passed + p)); failed=$((failed + f))
done < "$SRC/mayhem/upstream-tests.txt"

# --- 2) supplement: known-answer checks the upstream suite does not make (codec decoders on fixed blocks, ...) --------
runner="$TOUT/selftest"
[ -x "$runner" ] || { echo "missing $runner: mayhem/build.sh did not build it" >&2; failed=$((failed + 1)); }
if [ -x "$runner" ]; then
  out=$("$runner" 2>&1) ; rc=$?
  printf '%s\n' "$out" | grep -a -e '^FAIL ' || true
  sp=$(printf '%s\n' "$out" | grep -ac '^PASS '); sf=$(printf '%s\n' "$out" | grep -ac '^FAIL ')
  expected=21
  [ "$rc" -eq 0 ] || sf=$((sf + 1))
  [ "$((sp + sf))" -ge "$expected" ] || sf=$((sf + expected - sp - sf))
  echo "selftest: $sp passed, $sf failed"
  passed=$((passed + sp)); failed=$((failed + sf))
fi
emit_ctrf mldb-upstream-tests "$passed" "$failed" "$skipped"
