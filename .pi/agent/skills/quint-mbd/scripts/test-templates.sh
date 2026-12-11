#!/usr/bin/env bash
# Exercise the shipped templates with real Quint and a replay entry point.
set -euo pipefail
skill=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
command cp -f "$skill"/fixtures/replay/* "$work/"
command cp -f "$skill"/templates/*.sh "$skill"/templates/report.mjs "$work/"
cd "$work"
export SIMULATION_SAMPLES=8 SIMULATION_STEPS=4 TRACE_STEPS=4 RATE_SAMPLES=50 MIN_TRACES=2 MAX_TRACES=100
export SEED=1 OUT="$work/traces" CHECK_REPLAY_COVERAGE=1

expect_failure() {
  local expected=$1
  shift
  if "$@" >result.log 2>&1 || ! grep -Fq "$expected" result.log; then
    cat result.log >&2
    echo "Expected failure: $expected" >&2
    exit 1
  fi
  echo "Rejected: $expected"
}

simulate() {
  awk -v instance="$1" '/^COUNTEREXAMPLES=\(/ { print "INSTANCES+=(\"Hatch.qnt:" instance "\")" } { print }' \
    "$skill/templates/check.sh" >check.sh
}

# expect_report FOLDER TEXT...: write the report of the output kept in
# FOLDER, and expect each text in it.
expect_report() {
  local folder=$1 text
  shift
  QUINT_REPORT=$folder node report.mjs >result.log 2>&1 || { cat result.log >&2; exit 1; }
  for text in "$@"; do
    grep -Fq -- "$text" "$folder/index.html" || { echo "Expected in the report: $text" >&2; exit 1; }
  done
}

expect_failure 'Hatch.qnt has no entry' bash check.sh
simulate HatchInitial
expect_failure 'an observation holds in state 0' bash check.sh
simulate HatchDeadlock
expect_failure 'A step is disabled (a deadlock)' env QUINT_REPORT="$work/deadlock" bash check.sh
expect_report "$work/deadlock" '<span class="badge bad">failed</span> Simulation of <code>HatchDeadlock</code>' \
  '<code>check.sh</code> failed' 'A step is disabled (a deadlock).' \
  '<td>Simulation</td><td>0 of 1 instances passed, each 8 traces of 4 steps</td><td><span class="badge bad">failed</span></td>'
if grep -Fq 'passed</span> Simulation of <code>HatchDeadlock</code>' "$work/deadlock/index.html"; then
  echo 'Expected no passed simulation of HatchDeadlock in the report' >&2
  exit 1
fi
echo 'Accepted: the report of a failed simulation'
simulate HatchBroken
expect_failure 'HatchBroken: quint run failed' bash check.sh
simulate HatchMain
bash check.sh >result.log 2>&1 || { cat result.log >&2; exit 1; }
echo 'Accepted: guarded terminal idle'
command cp -f Hatch_test.qnt Hatch_test.qnt.orig
sed 's/then(close)/then(waitOpen(true))/' Hatch_test.qnt.orig >Hatch_test.qnt
expect_failure 'quint test of Hatch_test failed' env QUINT_REPORT="$work/failed-test" bash check.sh
expect_report "$work/failed-test" '<span class="badge bad">failed</span></td><td>no</td>' \
  '<td>Scenario tests</td><td>0 of 1 passed</td><td><span class="badge bad">failed</span></td>' '<td>Simulation</td><td>not run</td>'
if grep -Fq 'class="note">in <code>Hatch_test</code>' "$work/failed-test/index.html"; then
  echo 'Expected no module note when one test module has tests' >&2
  exit 1
fi
mv Hatch_test.qnt.orig Hatch_test.qnt
echo 'Accepted: the report of a failed scenario test'
# A shared module in a subfolder needs no entry in INSTANCES.
mkdir lib
printf 'module Lib {\n  pure val MAX_ROLL: int = 8\n}\n' >lib/Lib.qnt
command cp -f Hatch.qnt Hatch.qnt.orig
awk '{ sub(/1\.to\(8\)/, "1.to(MAX_ROLL)") } /^module Hatch \{/ { print; print "  import Lib.* from \"./lib/Lib\""; next } { print }' \
  Hatch.qnt.orig >Hatch.qnt
bash check.sh >result.log 2>&1 || { cat result.log >&2; exit 1; }
mv Hatch.qnt.orig Hatch.qnt
rm -r lib
echo 'Accepted: a shared module in a subfolder'
expect_failure 'too rare for the miss chance' env MISS_CHANCE=0.00001 bash check.sh
sed '/^echo "All Quint checks passed."/i\
counterexample Hatch.qnt HatchBroken unknownInvariant\
' check.sh >wrong-invariant.sh
expect_failure 'expected a violation of unknownInvariant, but found none' bash wrong-invariant.sh
sed '/^echo "All Quint checks passed."/i\
counterexample Hatch.qnt HatchBroken neverCloses,closedAfterClose\
' check.sh >two-invariants.sh
expect_failure 'HatchBroken: expected a violation of closedAfterClose, but found none' bash two-invariants.sh
sed '/^echo "All Quint checks passed."/i\
counterexample Hatch.qnt HatchBroken neverCloses\
' check.sh >counterexample.sh
bash counterexample.sh >result.log 2>&1 || { cat result.log >&2; exit 1; }

for instance in HatchDeadlock HatchInitial; do
  command cp -f "$skill/templates/generate-traces.sh" replay-instance.sh
  printf 'generate Hatch.qnt %s hatch\nwrite_manifest\n' "$instance" >>replay-instance.sh
  case $instance in
    HatchDeadlock) expect_failure 'shortest replay has 2 states, expected 5' bash replay-instance.sh ;;
    HatchInitial) expect_failure 'an observation holds in state 0' bash replay-instance.sh ;;
  esac
done
printf '%s\n' 'generate Hatch.qnt HatchReplay hatch' >>generate-traces.sh
expect_failure 'HatchReplay: over the miss chance with MAX_TRACES traces' env QUINT_REPORT="$work/over" bash generate-traces.sh
expect_report "$work/over" \
  '<span class="badge bad">failed</span> Replay of <code>HatchReplay</code>. Rate run: <span class="badge bad">over the miss chance</span>' \
  '<code>generate-traces.sh</code> stopped here: HatchReplay: over the miss chance with MAX_TRACES traces' \
  '<td>Trace counts</td><td>0 of 1 replay instances'
echo 'Accepted: the report of a generate line that fails after its rate run'
command cp -f "$skill/templates/generate-traces.sh" count.sh
printf 'generate Hatch.qnt HatchMain main\nwrite_manifest\n' >>count.sh
OUT="$work/count" MIN_TRACES=1 bash count.sh >result.log 2>&1 || { cat result.log >&2; exit 1; }
grep -Fq 'Wrote 2 traces of 4 steps' result.log || { cat result.log >&2; echo 'Expected 2 traces' >&2; exit 1; }
echo 'Accepted: a line writes the number of traces that meets the miss chance'
expect_failure 'HatchMain: over the miss chance with MAX_TRACES traces' env OUT="$work/count" MIN_TRACES=1 MAX_TRACES=1 bash count.sh
expect_failure 'MIN_TRACES (2) is more than MAX_TRACES (1)' env OUT="$work/count" MAX_TRACES=1 bash count.sh
# An unexpected error: a jq that fails stops the script in strip, not in fail.
mkdir fakebin
printf '#!/bin/sh\nexit 1\n' >fakebin/jq
chmod +x fakebin/jq
if env PATH="$work/fakebin:$PATH" OUT="$work/count" MIN_TRACES=1 QUINT_REPORT="$work/unexpected" bash count.sh >result.log 2>&1; then
  cat result.log >&2
  echo 'Expected a failure from the jq that fails' >&2
  exit 1
fi
expect_report "$work/unexpected" \
  'generate-traces.sh stopped on an unexpected error, with exit status 1, in the command: jq ' \
  '<span class="badge bad">failed</span> Replay of <code>HatchMain</code>'
echo 'Accepted: the report of an unexpected error'
command cp -f "$skill/templates/generate-traces.sh" generate-traces.sh
cat >>generate-traces.sh <<'ENTRIES'
scenarios Hatch_test.qnt Hatch_test hatch-scenarios closesTest
generate Hatch.qnt HatchReplay hatch reachedClosed=hatch-scenarios/closesTest
write_manifest
ENTRIES
sed 's/\(hatch-scenarios \)closesTest/\1missingTest/' generate-traces.sh >missing-scenario.sh
expect_failure 'missing scenario trace missingTest' bash missing-scenario.sh
command cp -f Hatch_test.qnt original-test.qnt
sed 's/then(close).expect(reachedClosed)/then(waitOpen(true)).expect(not(reachedClosed))/' original-test.qnt >Hatch_test.qnt
expect_failure 'closesTest does not witness reachedClosed' bash generate-traces.sh
# A scenario that reaches the observation, then ends with a `.fail()` step.
sed 's/expect(reachedClosed)/expect(reachedClosed).then(close.fail())/' original-test.qnt >Hatch_test.qnt
expect_failure 'closesTest ends with a .fail() step, so reachedClosed cannot be read at its end' bash generate-traces.sh
mv original-test.qnt Hatch_test.qnt

cat >commit-check.sh <<'ENTRYPOINT'
set -euo pipefail
bash check.sh
bash generate-traces.sh
bash verify-replay.sh "$OUT/manifest.txt" python3 replay.py "$OUT" "${REPLAY_FILTER:-*/*.itf.json}"
ENTRYPOINT
bash commit-check.sh >result.log 2>&1 || { cat result.log >&2; exit 1; }
tail -1 result.log
grep -Fq 'HatchReplay: 2 traces: no observation to reach' result.log || { cat result.log >&2; exit 1; }
echo 'Accepted: a line whose observations scenarios cover writes MIN_TRACES traces'
# A relative QUINT_REPORT is relative to the working directory of the caller.
mkdir caller
(cd caller && QUINT_REPORT=kept bash ../check.sh && QUINT_REPORT=kept bash ../generate-traces.sh) >result.log 2>&1 ||
  { cat result.log >&2; exit 1; }
[[ -f caller/kept/simulate.HatchMain.txt && -f caller/kept/generate.HatchReplay.txt && ! -e kept ]] ||
  { echo 'Expected the kept output in caller/kept' >&2; exit 1; }
echo 'Accepted: a relative QUINT_REPORT'
# The report reads what the scripts keep in QUINT_REPORT, and nothing else.
[[ ! -e report ]] || { echo 'Expected no kept output without QUINT_REPORT' >&2; exit 1; }
export QUINT_REPORT="$work/report"
# A README with a link whose text is code, and link syntax inside code.
printf '# Hatch\n\nSee [`Hatch.qnt`](Hatch.qnt) and [the **test**](Hatch_test.qnt), not `[code](here)`.\n' >README.md
# A second instance module with an invariant of the same name as the one in
# HatchBroken. Only the runs of its own module count for it.
printf 'module HatchStillOpen {\n  import Hatch(CLOSE_IN_STEP = false, IDLE_AFTER_CLOSE = true).*\n  invariant neverCloses: bool = not(closed)\n}\n' >>Hatch.qnt
{ bash commit-check.sh && bash counterexample.sh && node report.mjs; } >result.log 2>&1 ||
  { cat result.log >&2; exit 1; }
for text in 'id="spec-Hatch-qnt"' '<code>HatchBroken</code> breaks neverCloses' \
  '<code>reachedClosed</code>' '<code>closesTest</code>' 'meets the miss chance' '<code>MIN_TRACES</code>' \
  '/Hatch.qnt"><code>Hatch.qnt</code></a>' '/Hatch_test.qnt">the <strong>test</strong></a>' \
  '<code>[code](here)</code>' 'Run <code>quintLiveTest</code>' \
  '<code>neverCloses</code></a><br><span class="note">in <code>HatchBroken</code></span></td><td></td><td></td><td><code>HatchBroken</code></td>' \
  '<code>neverCloses</code></a><br><span class="note">in <code>HatchStillOpen</code></span></td><td></td><td></td><td></td>' \
  '<code>alreadyOpen</code></a><br><span class="note">in <code>HatchInitial</code></span>'; do
  grep -Fq "$text" report/index.html || { echo "Expected in the report: $text" >&2; exit 1; }
done
if grep -Fq 'badge bad' report/index.html; then
  echo 'Expected no failure in the report of a passing run' >&2
  exit 1
fi
echo 'Accepted: the report of a passing run'
MISS_CHANCE=0.07 expect_report "$work/report" 'The miss chance is 7%.'
echo 'Accepted: the miss chance as a percentage'
# A failed check.sh after a passing run: the page shows no result of the
# later stages of that run.
expect_failure 'expected a violation of unknownInvariant, but found none' bash wrong-invariant.sh
expect_report "$work/report" '<code>check.sh</code> failed' '<td>Replay</td><td>not run</td>' \
  '<td>Trace counts</td><td>not run</td>' 'The replay did not run.'
if grep -Fq 'Replay of <code>HatchReplay</code>' report/index.html; then
  echo 'Expected no replay result of the last run' >&2
  exit 1
fi
echo 'Accepted: the report of a failed check.sh after a passing run'
MUTATE_CLOSE=1 bash commit-check.sh >result.log 2>&1 && { echo 'Expected a failed replay' >&2; exit 1; }
node report.mjs >result.log 2>&1 || { cat result.log >&2; exit 1; }
grep -Fq '0 of 3 traces replayed' report/index.html || { echo 'Expected the failed replay in the report' >&2; exit 1; }
unset QUINT_REPORT
echo 'Accepted: the report of a failed replay'
# A failed generate-traces.sh after that run: the page shows its failure, and
# not the expected.txt of the replay before it.
expect_failure 'missing scenario trace missingTest' env QUINT_REPORT="$work/report" bash missing-scenario.sh
expect_report "$work/report" '<code>generate-traces.sh</code> failed' 'missing scenario trace missingTest' \
  '<td>Replay</td><td>not run</td>'
echo 'Accepted: the report of a failed generate-traces.sh'
expect_failure 'Quint replay receipts do not match the manifest' env REPLAY_FILTER='hatch/*.itf.json' bash commit-check.sh
grep -Fq -- '-hatch-scenarios/closesTest.itf.json' result.log
expect_failure 'closesTest.itf.json: close disagrees at state 1' env MUTATE_CLOSE=1 bash commit-check.sh
sed '/^scenarios Hatch_test.qnt/d' generate-traces.sh >stale-scenario.sh
command cp -R "$OUT" "$work/stale"
expect_failure 'scenario hatch-scenarios/closesTest was not generated in this run' env OUT="$work/stale" bash stale-scenario.sh
# A live run uses a separate output directory and can sample different paths.
SEED=7 OUT="$work/live" CHECK_REPLAY_COVERAGE=0 bash commit-check.sh >result.log 2>&1 || { cat result.log >&2; exit 1; }
if cmp -s "$OUT/hatch/trace_0.itf.json" "$work/live/hatch/trace_0.itf.json"; then
  echo 'Expected the live seed to produce a different trace' >&2
  exit 1
fi
SEED=7 OUT="$work/again" CHECK_REPLAY_COVERAGE=0 bash generate-traces.sh >result.log 2>&1 || { cat result.log >&2; exit 1; }
diff -r "$work/live" "$work/again"
echo 'Accepted: a separate live corpus changes with the seed and is reproducible'
