#!/usr/bin/env bash
# Typechecks, tests and simulates every Quint spec in this folder.
#
# 1. Typecheck every .qnt file.
# 2. Run `quint test` on each module of each *_test.qnt file.
# 3. Simulate each instance in INSTANCES. `quint run` checks every `invariant`
#    definition after every step, and counts the traces that reach each
#    `observation` definition. The run fails when Quint finds a violation,
#    when no invariant is checked, when no observation is counted, when an
#    observation is reached in 0 traces, when the observations are too rare
#    for the miss chance (another seed could miss one), or when a trace
#    ends before SIMULATION_STEPS steps (a deadlock). A model that
#    legitimately ends keeps running a no-op action guarded by its terminal
#    state. A run of state 0 fails when an observation holds there: it would
#    be reached in every trace, so it shows no branch. `quint run` exits with 0 for most of these failures, so
#    the script reads its output.
# 4. Simulate each instance in COUNTEREXAMPLES with only the named invariants.
#    The run fails when the output has no `[violation]` line. A non-zero exit
#    is not enough: a wrong invariant or module name also exits with 1.
#
# Every spec file (a .qnt file that is not a *_test.qnt file) needs at least
# one entry in INSTANCES.
#
# settings.sh holds the miss chance, the seed, and the number and length of
# the runs. When QUINT_REPORT names a folder, the script keeps the output of
# each Quint run there, for report.mjs.
set -euo pipefail
cd "$(dirname "$0")"
# shellcheck source=settings.sh
source settings.sh

# The instances to simulate, as FILE:MODULE.
INSTANCES=(
  # Queue.qnt:QueueCap3
)

# The instances that must break invariants, as FILE:MODULE:INVARIANT[,INVARIANT...].
COUNTEREXAMPLES=(
  # Buffer.qnt:BufferUnlocked:ringConsistent,fifo
)

fail() {
  echo "FAIL: $*"
  exit 1
}

# keep NAME: when QUINT_REPORT names a folder, keep the input there as NAME,
# for report.mjs.
keep() {
  if [[ -n ${QUINT_REPORT-} ]]; then
    mkdir -p "$QUINT_REPORT"
    cat >"$QUINT_REPORT/$1"
  else
    cat >/dev/null
  fi
}

if [[ -n ${QUINT_REPORT-} ]]; then rm -f "$QUINT_REPORT"/{test,simulate,counterexample}.*.txt; fi

specs=()
tests=()
for f in *.qnt; do
  case $f in
  *_test.qnt) tests+=("$f") ;;
  *) specs+=("$f") ;;
  esac
done

for f in ${specs[@]+"${specs[@]}"} ${tests[@]+"${tests[@]}"}; do
  echo "== typecheck $f"
  quint typecheck "$f"
done

for f in ${specs[@]+"${specs[@]}"}; do
  found=false
  for i in ${INSTANCES[@]+"${INSTANCES[@]}"}; do
    if [[ ${i%%:*} == "$f" ]]; then found=true; fi
  done
  if ! $found; then fail "$f has no entry in INSTANCES"; fi
done

for f in ${tests[@]+"${tests[@]}"}; do
  # shellcheck disable=SC2013 # a module name is one word
  for m in $(sed -n 's/^[[:space:]]*module[[:space:]]\{1,\}\([A-Za-z0-9_]\{1,\}\).*/\1/p' "$f"); do
    echo "== test $f $m"
    if ! output=$(quint test "$f" --main="$m" --seed="$SEED" --max-samples="$SIMULATION_SAMPLES" 2>&1); then
      echo "$output"
      fail "$f: quint test of $m failed"
    fi
    echo "$output"
    printf '# test %s %s\n%s\n' "$f" "$m" "$output" | keep "test.$m.txt"
  done
done

# simulate FILE MODULE
simulate() {
  local file=$1 main=$2 output min counts line
  echo "== simulate $main"
  if ! output=$(quint run "$file" --main="$main" --seed="$SEED" --max-steps="$SIMULATION_STEPS" --max-samples="$SIMULATION_SAMPLES" 2>&1); then
    echo "$output"
    fail "$main: quint run failed"
  fi
  grep -E '^\[ok\]|^Checked invariants|^Trace length|observed in' <<<"$output" || true
  if ! grep -q '^Checked invariants:' <<<"$output"; then fail "$main: no invariant was checked"; fi
  if ! grep -q 'was observed in' <<<"$output"; then fail "$main: no observation was counted"; fi
  if grep -q 'observed in 0 trace' <<<"$output"; then fail "$main: an observation was not reached"; fi
  counts=$(awk '$2 == "was" && $3 == "observed" && $4 == "in" && $5 ~ /^[0-9]+$/ { print $1, $5 }' <<<"$output")
  if ! line=$(bash miss-chance.sh "$SIMULATION_SAMPLES" "$SIMULATION_SAMPLES" <<<"$counts"); then
    fail "$main: an observation is too rare for the miss chance: $line. Raise SIMULATION_SAMPLES, or the weight of its branch."
  fi
  echo "$line"
  printf '# simulate %s %s %s %s %s\n%s\n' "$file" "$main" "$SIMULATION_SAMPLES" "$SIMULATION_STEPS" "$SEED" "$output" | keep "simulate.$main.txt"
  min=$(sed -n 's/^Trace length statistics:.*min=\([0-9]\{1,\}\).*/\1/p' <<<"$output")
  if [[ -z $min || $min -ne $((SIMULATION_STEPS + 1)) ]]; then
    fail "$main: a trace has ${min:-an unknown number of} states, not $((SIMULATION_STEPS + 1)). A step is disabled (a deadlock)."
  fi
  if ! output=$(quint run "$file" --main="$main" --seed="$SEED" --max-steps=0 --max-samples=100 2>&1); then
    echo "$output"
    fail "$main: quint run of state 0 failed"
  fi
  if grep -E 'was observed in [1-9]' <<<"$output"; then
    fail "$main: an observation holds in state 0. Make it false in state 0."
  fi
}

# counterexample FILE MODULE INVARIANTS (comma-separated)
counterexample() {
  local file=$1 main=$2 invariants=$3 output
  echo "== simulate $main (expect a violation of $invariants)"
  # shellcheck disable=SC2086 # split the invariant names into arguments
  output=$(quint run "$file" --main="$main" --seed="$SEED" --max-steps="$SIMULATION_STEPS" --max-samples="$SIMULATION_SAMPLES" \
    --invariants ${invariants//,/ } 2>&1) || true
  if ! grep -q '^\[violation\]' <<<"$output"; then
    echo "$output"
    fail "$main: expected a violation of $invariants, but found none"
  fi
  echo "[ok] Violation found, as expected."
  printf '# counterexample %s %s %s\n%s\n' "$file" "$main" "$invariants" "$output" | keep "counterexample.$main.${invariants//,/-}.txt"
}

for i in ${INSTANCES[@]+"${INSTANCES[@]}"}; do
  simulate "${i%%:*}" "${i#*:}"
done

for c in ${COUNTEREXAMPLES[@]+"${COUNTEREXAMPLES[@]}"}; do
  IFS=: read -r file main invariants <<<"$c"
  counterexample "$file" "$main" "$invariants"
done

echo "All Quint checks passed."
