#!/usr/bin/env bash
# Writes the Quint traces that the replay suites read, in the Informal Trace
# Format (ITF).
#
# - A `generate` line writes random traces of an instance with
#   `quint run --mbt`. First, a rate run of RATE_SAMPLES random runs measures
#   how often the runs reach each observation that the line does not map to
#   a scenario. From these rates, the script calculates the number of traces
#   that meets the miss chance, and writes that number, but not fewer than
#   MIN_TRACES. It fails when MAX_TRACES traces do not meet the miss chance:
#   raise the weight of the branch of the rarest observation, or name a
#   scenario that exercises it, using OBSERVATION=FOLDER/TEST. Generate that
#   scenario earlier in this invocation. Quint checks every invariant while
#   it writes the traces, so the script fails when a spec breaks an
#   invariant. The script also fails when an observation is reached in none
#   of the written traces: the replay then misses that state.
# - A `scenarios` line writes one trace for each scenario test of a test
#   module with `quint test`. These traces record no actions, so the replay
#   reads each action from the `lastCall` variable of the spec. The script
#   fails when a selected scenario is missing or has no calls. An unselected
#   test with no calls is left out of the replay.
#
# When the script fails for an instance, it deletes the traces of that
# instance, so that no rejected trace stays in the folder to commit.
#
# settings.sh holds the miss chance, the seed and the numbers of runs and
# traces. The seed is fixed, so the same specs give the same rates, counts
# and traces. A live run sets SEED to a random value and OUT to a temporary
# folder. Set CHECK_REPLAY_COVERAGE=0 for live exploration only: a line over
# the miss chance then writes MAX_TRACES traces, and a trace set that misses
# an observation passes. The fixed corpus must still pass with coverage
# enabled. VERBOSE=1 prints the random coverage.
#
# When QUINT_REPORT names a folder, the script keeps the output of each Quint
# run there, for report.mjs. When the script fails, it also keeps its failure
# message there, in generate-failure.txt. An unexpected error, such as a
# command that fails under set -e, gives a general message with the exit
# status and the command. At its start, it deletes the kept files of its last
# run, and expected.txt and replayed.txt of verify-replay.sh: they describe
# the traces of the last run. A relative QUINT_REPORT is relative to the
# working directory of the caller.
set -euo pipefail
shopt -s nullglob
if [[ -n ${QUINT_REPORT-} && $QUINT_REPORT != /* ]]; then QUINT_REPORT=$PWD/$QUINT_REPORT; fi
cd "$(dirname "$0")"
# shellcheck source=settings.sh
source settings.sh

# The trace folder of the project, relative to this folder. Set it to a
# folder in the test tree of the project, where the replay suites can read
# files.
OUT=${OUT:-../tests/quint-traces}
CHECK_REPLAY_COVERAGE=${CHECK_REPLAY_COVERAGE:-1}
written_scenarios=()
scenario_files=()
scenario_modules=()
generated=()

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
  rm -f "$QUINT_REPORT"/{generate,scenarios,rates}.*.txt "$QUINT_REPORT"/{generate-failure,expected,replayed}.txt
fi

# stopped: when the script exits with a failure that fail did not keep, such
# as an error under set -e, keep a general message for report.mjs. bash 3.2
# gives no reliable line number in a trap, so the message names the command
# that failed. set -E makes the ERR trap run in functions too.
stopped() {
  local status=$?
  if (( status != 0 )) && [[ -n ${QUINT_REPORT-} && ! -e $QUINT_REPORT/generate-failure.txt ]]; then
    echo "generate-traces.sh stopped on an unexpected error, with exit status $status${error_command:+, in the command: $error_command}" |
      keep generate-failure.txt
  fi
}
error_command=''
set -E
trap 'error_command=$BASH_COMMAND' ERR
trap stopped EXIT

# fail FOLDER MESSAGE: delete the traces in FOLDER (if FOLDER is not empty),
# keep the message for report.mjs, then stop.
fail() {
  if [[ -n $1 ]]; then rm -rf "$1"; fi
  echo "FAIL: $2"
  echo "$2" | keep generate-failure.txt
  exit 1
}

if (( MIN_TRACES > MAX_TRACES )); then
  fail '' "MIN_TRACES ($MIN_TRACES) is more than MAX_TRACES ($MAX_TRACES)"
fi
rm -f "$OUT/manifest.txt"

# strip FOLDER: remove the creation time, so that a file changes only when
# its trace does.
strip() {
  local f
  for f in "$1"/*.itf.json; do
    jq -c 'del(."#meta".description, ."#meta".timestamp)' "$f" >"$f.tmp"
    mv "$f.tmp" "$f"
    generated+=("${f#"$OUT/"}")
  done
}

write_manifest() {
  local message='No replay traces were generated'
  [[ -n ${generated[*]-} ]] || { echo "$message" >&2; echo "$message" | keep generate-failure.txt; exit 1; }
  printf '%s\n' "${generated[@]}" | LC_ALL=C sort > "$OUT/manifest.txt.tmp"
  mv "$OUT/manifest.txt.tmp" "$OUT/manifest.txt"
}

# observed: the lines `NAME COUNT` of the observations in the output of a
# Quint run.
observed() {
  awk '$2 == "was" && $3 == "observed" && $4 == "in" && $5 ~ /^[0-9]+$/ { print $1, $5 }'
}

# generate FILE MODULE FOLDER [OBSERVATION=FOLDER/TEST ...]
generate() {
  local file=$1 main=$2 folder=$3 dir="$OUT/$3" steps=$TRACE_STEPS output traces line needed status=ok
  local counts name count assignment scenario i min initial found mappings
  local -a missing=()
  shift 3
  mappings="$*"
  for assignment in "$@"; do
    [[ $assignment == *=* ]] || fail "$dir" "$main: expected OBSERVATION=FOLDER/TEST, got $assignment"
  done
  # The rate run: how often the random runs reach each observation that no
  # scenario covers, and from that, the number of traces to write.
  if ! output=$(quint run "$file" --main="$main" --seed="$SEED" \
    --max-steps="$steps" --max-samples="$RATE_SAMPLES" 2>&1); then
    echo "$output"
    fail "$dir" "$main: quint run of the rate run failed"
  fi
  counts=$(observed <<<"$output")
  for assignment in "$@"; do
    counts=$(awk -v name="${assignment%%=*}" '$1 != name' <<<"$counts")
  done
  if line=$(bash miss-chance.sh "$RATE_SAMPLES" "$MAX_TRACES" <<<"$counts"); then
    needed=$(sed -n 's/.* \([0-9][0-9]*\) traces meet it.*/\1/p' <<<"$line")
    traces=$(( ${needed:-0} > MIN_TRACES ? ${needed:-0} : MIN_TRACES ))
    line=$(bash miss-chance.sh "$RATE_SAMPLES" "$traces" <<<"$counts")
  else
    status=over
    traces=$MAX_TRACES
  fi
  printf '# rates %s %s %s %s\n%s\n' "$file" "$main" "$traces" "$status" "$line" | keep "rates.$main.txt"
  if [[ $status == over && $CHECK_REPLAY_COVERAGE != 0 ]]; then
    fail "$dir" "$main: over the miss chance with MAX_TRACES traces: $line. Raise the weight of the branch of the rarest observation, or map that observation to a scenario."
  fi
  echo "$main: $line"
  # Delete the old traces: a smaller run leaves old files with higher numbers.
  rm -rf "$dir"
  mkdir -p "$dir"
  if ! output=$(quint run "$file" --main="$main" --mbt --seed="$SEED" \
    --max-steps="$steps" --max-samples="$traces" --n-traces="$traces" \
    --out-itf="$dir/trace_{seq}.itf.json" 2>&1); then
    echo "$output"
    fail "$dir" "$main: quint run failed"
  fi
  grep -q '^Checked invariants: .\{1,\}' <<<"$output" || fail "$dir" "$main: no invariant was checked"
  counts=$(observed <<<"$output")
  [ -n "$counts" ] || fail "$dir" "$main: no observation was counted"
  min=$(sed -n 's/^Trace length statistics:.*min=\([0-9][0-9]*\).*/\1/p' <<<"$output")
  [[ $min == "$((steps + 1))" ]] || fail "$dir" "$main: shortest replay has ${min:-an unknown number of} states, expected $((steps + 1))"
  initial=$(quint run "$file" --main="$main" --seed="$SEED" --max-steps=0 --max-samples=100 2>&1) || {
    echo "$initial" >&2; fail "$dir" "$main: initial state check failed"
  }
  if grep -Eq 'was observed in [1-9]' <<<"$initial"; then
    fail "$dir" "$main: an observation holds in state 0"
  fi
  if [[ ${VERBOSE:-0} == 1 ]]; then grep 'was observed in' <<<"$output"; fi
  for assignment in "$@"; do
    name=${assignment%%=*}
    scenario=${assignment#*=}
    awk -v name="$name" '$1 == name { found = 1 } END { exit !found }' <<<"$counts" ||
      fail "$dir" "$main: unknown observation $name"
    found=false
    for i in "${!written_scenarios[@]}"; do
      if [[ ${written_scenarios[$i]} == "$scenario" ]]; then
        found=true
        bash verify-witness.sh "${scenario_files[$i]}" "${scenario_modules[$i]}" "${scenario##*/}" \
          "$name" "$OUT/$scenario.itf.json" "$SEED" || fail "$dir" "$main: invalid scenario witness for $name"
        break
      fi
    done
    $found || fail "$dir" "$main: scenario $scenario was not generated in this run"
    echo "$main: $scenario witnesses $name"
  done
  if [[ $CHECK_REPLAY_COVERAGE != 0 ]]; then
    while read -r name count; do
      if [[ $count != 0 ]]; then continue; fi
      found=false
      for assignment in "$@"; do
        if [[ ${assignment%%=*} == "$name" ]]; then found=true; break; fi
      done
      if ! $found; then missing+=("$name"); fi
    done <<<"$counts"
    if [[ -n ${missing[*]-} ]]; then
      fail "$dir" "$main: the replay traces miss observations: ${missing[*]}"
    fi
  fi
  set -- "$dir"/trace_*.itf.json
  [[ $# == "$traces" ]] || fail "$dir" "$main: expected $traces random traces, got $#"
  strip "$dir"
  printf '# generate %s %s %s %s %s %s %s\n%s\n' "$file" "$main" "$folder" "$traces" "$steps" "$SEED" "$mappings" "$output" |
    keep "generate.$main.txt"
  echo "Wrote $(find "$dir" -name '*.itf.json' | wc -l | tr -d ' ') traces of $steps steps to $dir"
}

# scenarios FILE MODULE FOLDER [REQUIRED_TEST ...]
scenarios() {
  local file=$1 main=$2 folder=$3 dir="$OUT/$3" output f test_name
  shift 3
  printf '# scenarios %s %s %s %s\n' "$file" "$main" "$folder" "$*" | keep "scenarios.$main.txt"
  rm -rf "$dir"
  mkdir -p "$dir"
  if ! output=$(quint test "$file" --main="$main" --seed="$SEED" \
    --out-itf="$dir/{test}.itf.json" 2>&1); then
    echo "$output"
    fail "$dir" "$main: quint test failed"
  fi
  for f in "$dir"/*.itf.json; do
    if jq -e '(.vars | length) == 0 or (.states | length) < 2' "$f" >/dev/null; then
      rm "$f"
    elif ! jq -e '.vars | any(. == "lastCall" or endswith("::lastCall"))' "$f" >/dev/null; then
      fail "$dir" "$main: $(basename "$f") has no lastCall variable, so the replay cannot read its actions."
    elif ! jq -e 'any(.states[1:][]; any(to_entries[];
        (.key == "lastCall" or (.key | endswith("::lastCall"))) and (.value.tag? // "NoCall") != "NoCall"))' "$f" >/dev/null; then
      rm "$f"
    fi
  done
  for test_name in "$@"; do
    [[ -f $dir/$test_name.itf.json ]] || fail "$dir" "$main: missing scenario trace $test_name"
  done
  set -- "$dir"/*.itf.json
  (( $# > 0 )) || fail "$dir" "$main: no replayable scenario traces"
  strip "$dir"
  for f in "$@"; do
    test_name=${f##*/}
    written_scenarios+=("$folder/${test_name%.itf.json}")
    scenario_files+=("$file")
    scenario_modules+=("$main")
  done
  echo "Wrote $(find "$dir" -name '*.itf.json' | wc -l | tr -d ' ') scenario traces to $dir"
}

# One line for each replayed instance, and for each test module to replay.
# generate Queue.qnt QueueReplay queue
# scenarios HashMap_test.qnt HashMap_test hashmap-scenarios growsTwiceTest
# generate HashMap.qnt HashMapReplay hashmap twiceGrown=hashmap-scenarios/growsTwiceTest
# write_manifest
