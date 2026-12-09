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
# 4. Simulate each instance in COUNTEREXAMPLES once for each named invariant,
#    with only that invariant. A run fails when its output has no
#    `[violation]` line, so the instance must break each invariant in the
#    list. A non-zero exit is not enough: a wrong invariant or module name
#    also exits with 1.
#
# Every spec file (a .qnt file that is not a *_test.qnt file) needs at least
# one entry in INSTANCES. The script reads only the top level of this folder.
# Put a shared module that has no instance in a subfolder, such as lib/, and
# import it from there.
#
# settings.sh holds the miss chance, the seed, and the number and length of
# the runs. When QUINT_REPORT names a folder, the script keeps the output of
# each Quint run there, for report.mjs. The header line of each kept file ends
# with the status of the run: ok or failed. When the script fails, it also
# keeps its failure message there, in check-failure.txt. An unexpected error,
# such as a command that fails under set -e, gives a general message with the
# exit status and the command. This script is the first stage of the report,
# so at its start it deletes every kept file in QUINT_REPORT except
# live-runs.tsv: the kept files of its last run, and those of
# generate-traces.sh and verify-replay.sh. A relative QUINT_REPORT is relative
# to the working directory of the caller.
set -euo pipefail
if [[ -n ${QUINT_REPORT-} && $QUINT_REPORT != /* ]]; then QUINT_REPORT=$PWD/$QUINT_REPORT; fi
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

# fail MESSAGE: keep the message for report.mjs, then stop.
fail() {
  echo "FAIL: $*"
  echo "$*" | keep check-failure.txt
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

if [[ -n ${QUINT_REPORT-} ]]; then
  rm -f "$QUINT_REPORT"/{test,simulate,counterexample,generate,scenarios,rates}.*.txt \
    "$QUINT_REPORT"/{check-failure,generate-failure,expected,replayed}.txt
fi

# stopped: when the script exits with a failure that fail did not keep, such
# as an error under set -e, keep a general message for report.mjs. bash 3.2
# gives no reliable line number in a trap, so the message names the command
# that failed. set -E makes the ERR trap run in functions too.
stopped() {
  local status=$?
  if (( status != 0 )) && [[ -n ${QUINT_REPORT-} && ! -e $QUINT_REPORT/check-failure.txt ]]; then
    echo "check.sh stopped on an unexpected error, with exit status $status${error_command:+, in the command: $error_command}" |
      keep check-failure.txt
  fi
}
error_command=''
set -E
trap 'error_command=$BASH_COMMAND' ERR
trap stopped EXIT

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
  quint typecheck "$f" || fail "$f: quint typecheck failed"
done

for f in ${specs[@]+"${specs[@]}"}; do
  found=false
  for i in ${INSTANCES[@]+"${INSTANCES[@]}"}; do
    if [[ ${i%%:*} == "$f" ]]; then found=true; fi
  done
  if ! $found; then fail "$f has no entry in INSTANCES. If it is a shared module with no instance, move it to a subfolder, such as lib/."; fi
done

for f in ${tests[@]+"${tests[@]}"}; do
  # shellcheck disable=SC2013 # a module name is one word
  for m in $(sed -n 's/^[[:space:]]*module[[:space:]]\{1,\}\([A-Za-z0-9_]\{1,\}\).*/\1/p' "$f"); do
    echo "== test $f $m"
    if output=$(quint test "$f" --main="$m" --seed="$SEED" --max-samples="$SIMULATION_SAMPLES" 2>&1); then status=ok; else status=failed; fi
    echo "$output"
    printf '# test %s %s %s\n%s\n' "$f" "$m" "$status" "$output" | keep "test.$m.txt"
    if [[ $status != ok ]]; then fail "$f: quint test of $m failed"; fi
  done
done

# simulate FILE MODULE
simulate() {
  local file=$1 main=$2 output initial min counts line header ran=true
  echo "== simulate $main"
  output=$(quint run "$file" --main="$main" --seed="$SEED" --max-steps="$SIMULATION_STEPS" --max-samples="$SIMULATION_SAMPLES" 2>&1) || ran=false
  # Keep the output as failed until every check below passes, because a
  # failed check stops the script.
  header="# simulate $file $main $SIMULATION_SAMPLES $SIMULATION_STEPS $SEED"
  printf '%s failed\n%s\n' "$header" "$output" | keep "simulate.$main.txt"
  if ! $ran; then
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
  min=$(sed -n 's/^Trace length statistics:.*min=\([0-9]\{1,\}\).*/\1/p' <<<"$output")
  if [[ -z $min || $min -ne $((SIMULATION_STEPS + 1)) ]]; then
    fail "$main: a trace has ${min:-an unknown number of} states, not $((SIMULATION_STEPS + 1)). A step is disabled (a deadlock)."
  fi
  if ! initial=$(quint run "$file" --main="$main" --seed="$SEED" --max-steps=0 --max-samples=100 2>&1); then
    echo "$initial"
    fail "$main: quint run of state 0 failed"
  fi
  if grep -E 'was observed in [1-9]' <<<"$initial"; then
    fail "$main: an observation holds in state 0. Make it false in state 0."
  fi
  printf '%s ok\n%s\n' "$header" "$output" | keep "simulate.$main.txt"
}

# counterexample FILE MODULE INVARIANTS (comma-separated): one run for each
# invariant, which must break it.
counterexample() {
  local file=$1 main=$2 invariant output status
  local -a names
  IFS=, read -r -a names <<<"$3"
  if (( ${#names[@]} == 0 )); then fail "$main: COUNTEREXAMPLES names no invariant"; fi
  for invariant in ${names[@]+"${names[@]}"}; do
    echo "== simulate $main (expect a violation of $invariant)"
    output=$(quint run "$file" --main="$main" --seed="$SEED" --max-steps="$SIMULATION_STEPS" --max-samples="$SIMULATION_SAMPLES" \
      --invariants "$invariant" 2>&1) || true
    if grep -q '^\[violation\]' <<<"$output"; then status=ok; else status=failed; fi
    printf '# counterexample %s %s %s %s\n%s\n' "$file" "$main" "$invariant" "$status" "$output" | keep "counterexample.$main.$invariant.txt"
    if [[ $status != ok ]]; then
      echo "$output"
      fail "$main: expected a violation of $invariant, but found none"
    fi
    echo "[ok] Violation found, as expected."
  done
}

for i in ${INSTANCES[@]+"${INSTANCES[@]}"}; do
  simulate "${i%%:*}" "${i#*:}"
done

for c in ${COUNTEREXAMPLES[@]+"${COUNTEREXAMPLES[@]}"}; do
  IFS=: read -r file main invariants <<<"$c"
  counterexample "$file" "$main" "$invariants"
done

echo "All Quint checks passed."
