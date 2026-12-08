#!/usr/bin/env bash
# Exercise the shipped templates with real Quint and a replay entry point.
set -euo pipefail
skill=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
command cp -f "$skill"/fixtures/replay/* "$work/"
command cp -f "$skill"/templates/*.sh "$skill"/templates/report.mjs "$work/"
cd "$work"
export SAMPLES=8 STEPS=4 SEED=1 OUT="$work/traces" CHECK_REPLAY_COVERAGE=1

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

expect_failure 'Hatch.qnt has no entry' bash check.sh
simulate HatchInitial
expect_failure 'an observation holds in state 0' bash check.sh
simulate HatchDeadlock
expect_failure 'A step is disabled (a deadlock)' bash check.sh
simulate HatchBroken
expect_failure 'HatchBroken: quint run failed' bash check.sh
simulate HatchMain
bash check.sh >result.log 2>&1 || { cat result.log >&2; exit 1; }
echo 'Accepted: guarded terminal idle'
expect_failure 'too rare for the miss chance' env MISS_CHANCE=0.00001 bash check.sh
sed '/^echo "All Quint checks passed."/i\
counterexample Hatch.qnt HatchBroken unknownInvariant\
' check.sh >wrong-invariant.sh
expect_failure 'expected a violation of unknownInvariant, but found none' bash wrong-invariant.sh
sed '/^echo "All Quint checks passed."/i\
counterexample Hatch.qnt HatchBroken neverCloses\
' check.sh >counterexample.sh
bash counterexample.sh >result.log 2>&1 || { cat result.log >&2; exit 1; }

for instance in HatchDeadlock HatchInitial; do
  command cp -f "$skill/templates/generate-traces.sh" replay-instance.sh
  printf 'generate Hatch.qnt %s hatch 2 4\nwrite_manifest\n' "$instance" >>replay-instance.sh
  case $instance in
    HatchDeadlock) expect_failure 'shortest replay has 2 states, expected 5' bash replay-instance.sh ;;
    HatchInitial) expect_failure 'an observation holds in state 0' bash replay-instance.sh ;;
  esac
done
printf '%s\n' 'generate Hatch.qnt HatchReplay hatch 2 4' >>generate-traces.sh
expect_failure 'the replay traces miss observations: reachedClosed' bash generate-traces.sh
command cp -f "$skill/templates/generate-traces.sh" generate-traces.sh
cat >>generate-traces.sh <<'ENTRIES'
scenarios Hatch_test.qnt Hatch_test hatch-scenarios closesTest
generate Hatch.qnt HatchReplay hatch 2 4 reachedClosed=hatch-scenarios/closesTest
write_manifest
ENTRIES
sed 's/\(hatch-scenarios \)closesTest/\1missingTest/' generate-traces.sh >missing-scenario.sh
expect_failure 'missing scenario trace missingTest' bash missing-scenario.sh
command cp -f Hatch_test.qnt original-test.qnt
sed 's/then(close).expect(reachedClosed)/then(waitOpen(true)).expect(not(reachedClosed))/' original-test.qnt >Hatch_test.qnt
expect_failure 'closesTest does not witness reachedClosed' bash generate-traces.sh
mv original-test.qnt Hatch_test.qnt

cat >commit-check.sh <<'ENTRYPOINT'
set -euo pipefail
bash check.sh
bash generate-traces.sh
bash verify-replay.sh "$OUT/manifest.txt" python3 replay.py "$OUT" "${REPLAY_FILTER:-*/*.itf.json}"
ENTRYPOINT
bash commit-check.sh >result.log 2>&1 || { cat result.log >&2; exit 1; }
tail -1 result.log
find "$OUT" -type f -exec cksum {} + | sort >corpus.before
RATES=50 bash generate-traces.sh >result.log 2>&1 || { cat result.log >&2; exit 1; }
grep -Fq 'HatchReplay: 2 traces: no observation to reach' result.log
find "$OUT" -type f -exec cksum {} + | sort | diff corpus.before -
echo 'Accepted: a rate run leaves out mapped observations and writes no traces'
# The report reads what the scripts keep in QUINT_REPORT, and nothing else.
[[ ! -e report ]] || { echo 'Expected no kept output without QUINT_REPORT' >&2; exit 1; }
export QUINT_REPORT="$work/report"
{ bash commit-check.sh && bash counterexample.sh && RATES=50 bash generate-traces.sh && node report.mjs; } >result.log 2>&1 ||
  { cat result.log >&2; exit 1; }
for text in 'id="spec-Hatch-qnt"' '<code>HatchBroken</code> breaks neverCloses' \
  '<code>reachedClosed</code>' '<code>closesTest</code>' 'meets the miss chance'; do
  grep -Fq "$text" report/index.html || { echo "Expected in the report: $text" >&2; exit 1; }
done
if grep -Fq 'badge bad' report/index.html; then
  echo 'Expected no failure in the report of a passing run' >&2
  exit 1
fi
echo 'Accepted: the report of a passing run'
MUTATE_CLOSE=1 bash commit-check.sh >result.log 2>&1 && { echo 'Expected a failed replay' >&2; exit 1; }
node report.mjs >result.log 2>&1 || { cat result.log >&2; exit 1; }
grep -Fq '0 of 3 traces replayed' report/index.html || { echo 'Expected the failed replay in the report' >&2; exit 1; }
unset QUINT_REPORT
echo 'Accepted: the report of a failed replay'
command cp -f "$skill/templates/generate-traces.sh" rates.sh
printf 'generate Hatch.qnt HatchReplay hatch 2 4\nwrite_manifest\n' >>rates.sh
expect_failure 'over the miss chance: HatchReplay' env RATES=50 bash rates.sh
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
