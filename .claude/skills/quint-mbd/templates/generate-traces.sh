#!/usr/bin/env bash
# Writes the Quint traces that the replay suites read, in the Informal Trace
# Format (ITF).
#
# - A `generate` line writes random traces of an instance with
#   `quint run --mbt`. Quint checks every invariant while it writes the
#   traces, so the script fails when a spec breaks an invariant. The script
#   also fails when an observation is reached in none of the written traces:
#   the replay then misses that state. Increase the bounds or name a scenario
#   that exercises it, using OBSERVATION=FOLDER/TEST. Generate that scenario
#   earlier in this invocation.
# - A `scenarios` line writes one trace for each scenario test of a test
#   module with `quint test`. These traces record no actions, so the replay
#   reads each action from the `lastCall` variable of the spec. The script
#   fails when a selected scenario is missing or has no calls. An unselected
#   test with no calls is left out of the replay.
#
# When the script fails for an instance, it deletes the traces of that
# instance, so that no rejected trace stays in the folder to commit.
#
# SEED (default 1) is fixed, so the same spec gives the same traces. A live
# run sets SEED to a random value and OUT to a temporary folder. TRACES
# (default 20) and STEPS (default 40) set the defaults for every instance.
# Set CHECK_REPLAY_COVERAGE=0 for live exploration only. The fixed corpus
# must still pass with coverage enabled. VERBOSE=1 prints the random coverage.
#
# RATES=SAMPLES makes a rate run, which writes no traces. For each `generate`
# line, a run of SAMPLES traces measures how often its random traces reach
# each observation that the line does not map to a scenario. The script then
# prints the chance that the traces of the line miss one of these
# observations, and the number of traces that meets the miss chance in
# miss-chance.sh. It fails when a line does not meet the miss chance. Put
# each printed line as a comment above its `generate` line.
#
# When QUINT_REPORT names a folder, the script keeps the output of each Quint
# run there, for report.mjs.
set -euo pipefail
shopt -s nullglob
cd "$(dirname "$0")"

# The test resources folder of the project, relative to this folder.
OUT=${OUT:-../src/test/resources/quint-traces}
SEED=${SEED:-1}
TRACES=${TRACES:-20}
STEPS=${STEPS:-40}
CHECK_REPLAY_COVERAGE=${CHECK_REPLAY_COVERAGE:-1}
RATES=${RATES:-0}
written_scenarios=()
scenario_files=()
scenario_modules=()
generated=()
over_miss_chance=()
if [[ $RATES == 0 ]]; then rm -f "$OUT/manifest.txt"; fi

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
  if [[ $RATES == 0 ]]; then rm -f "$QUINT_REPORT"/{generate,scenarios}.*.txt; else rm -f "$QUINT_REPORT"/rates.*.txt; fi
fi

# fail FOLDER MESSAGE: delete the traces in FOLDER, then stop.
fail() {
  rm -rf "$1"
  echo "FAIL: $2"
  exit 1
}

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
  if [[ $RATES != 0 ]]; then
    [[ -z ${over_miss_chance[*]-} ]] || { echo "FAIL: over the miss chance: ${over_miss_chance[*]}"; exit 1; }
    return
  fi
  [[ -n ${generated[*]-} ]] || { echo 'No replay traces were generated' >&2; exit 1; }
  printf '%s\n' "${generated[@]}" | LC_ALL=C sort > "$OUT/manifest.txt.tmp"
  mv "$OUT/manifest.txt.tmp" "$OUT/manifest.txt"
}

# rates FILE MODULE FOLDER [TRACES] [STEPS] [OBSERVATION=FOLDER/TEST ...]:
# the rate run of one `generate` line.
rates() {
  local file=$1 main=$2 traces=${4:-$TRACES} steps=${5:-$STEPS} output counts assignment line
  if [ "$#" -ge 5 ]; then shift 5; else set --; fi
  if ! output=$(quint run "$file" --main="$main" --seed="$SEED" \
    --max-steps="$steps" --max-samples="$RATES" 2>&1); then
    echo "$output"
    echo "FAIL: $main: quint run failed"
    exit 1
  fi
  counts=$(awk '$2 == "was" && $3 == "observed" && $4 == "in" && $5 ~ /^[0-9]+$/ { print $1, $5 }' <<<"$output")
  for assignment in "$@"; do
    counts=$(awk -v name="${assignment%%=*}" '$1 != name' <<<"$counts")
  done
  local status=ok
  if ! line=$(bash miss-chance.sh "$RATES" "$traces" <<<"$counts"); then
    over_miss_chance+=("$main")
    status=over
  fi
  echo "$main: $line"
  printf '# rates %s %s %s %s\n%s\n' "$file" "$main" "$traces" "$status" "$line" | keep "rates.$main.txt"
}

# generate FILE MODULE FOLDER [TRACES] [STEPS] [OBSERVATION=FOLDER/TEST ...]
generate() {
  if [[ $RATES != 0 ]]; then
    rates "$@"
    return
  fi
  local file=$1 main=$2 folder=$3 dir="$OUT/$3" traces=${4:-$TRACES} steps=${5:-$STEPS} output
  local counts name count assignment scenario i min initial found mappings
  local -a missing=()
  if [ "$#" -ge 5 ]; then shift 5; else set --; fi
  mappings="$*"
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
  counts=$(awk '$2 == "was" && $3 == "observed" && $4 == "in" && $5 ~ /^[0-9]+$/ { print $1, $5 }' <<<"$output")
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
    [[ $assignment == *=* ]] || fail "$dir" "$main: expected OBSERVATION=FOLDER/TEST, got $assignment"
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
  if [[ $RATES != 0 ]]; then return; fi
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
# Above each `generate` line, a comment holds the line that the rate run
# printed for it.
# generate Queue.qnt QueueCap3 queue
# generate HashMap.qnt HashMapSmall hashmap 20 60
# scenarios HashMap_test.qnt HashMap_test hashmap-scenarios growsTwiceTest
# generate HashMap.qnt HashMapReplay hashmap 20 60 twiceGrown=hashmap-scenarios/growsTwiceTest
# write_manifest
