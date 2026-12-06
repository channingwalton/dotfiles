#!/usr/bin/env bash
# Writes the Quint traces that the replay suites read, in the Informal Trace
# Format (ITF).
#
# - A `generate` line writes random traces of an instance with
#   `quint run --mbt`. Quint checks every invariant while it writes the
#   traces, so the script fails when a spec breaks an invariant. The script
#   also fails when an observation is reached in none of the written traces:
#   the replay then misses that state. Give that instance more traces or more
#   steps in its `generate` line.
# - A `scenarios` line writes one trace for each scenario test of a test
#   module with `quint test`. These traces record no actions, so the replay
#   reads each action from the `lastCall` variable of the spec. The script
#   fails when a trace has no `lastCall` variable. A test with no state (only
#   `assert`) gives no trace.
#
# When the script fails for an instance, it deletes the traces of that
# instance, so that no rejected trace stays in the folder to commit.
#
# SEED (default 1) is fixed, so the same spec gives the same traces. A live
# run sets SEED to a random value and OUT to a temporary folder. TRACES
# (default 20) and STEPS (default 40) set the defaults for every instance.
set -euo pipefail
shopt -s nullglob
cd "$(dirname "$0")"

# The test resources folder of the project, relative to this folder.
OUT=${OUT:-../src/test/resources/quint-traces}
SEED=${SEED:-1}
TRACES=${TRACES:-20}
STEPS=${STEPS:-40}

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
  done
}

# generate FILE MODULE FOLDER [TRACES] [STEPS]
generate() {
  local file=$1 main=$2 dir="$OUT/$3" traces=${4:-$TRACES} steps=${5:-$STEPS} output
  # Delete the old traces: a smaller run leaves old files with higher numbers.
  rm -rf "$dir"
  mkdir -p "$dir"
  if ! output=$(quint run "$file" --main="$main" --mbt --seed="$SEED" \
    --max-steps="$steps" --max-samples="$traces" --n-traces="$traces" \
    --out-itf="$dir/trace_{seq}.itf.json" 2>&1); then
    echo "$output"
    fail "$dir" "$main: quint run failed"
  fi
  if grep -q 'observed in 0 trace' <<<"$output"; then
    grep 'observed in' <<<"$output"
    fail "$dir" "$main: the traces miss an observation. Give $main more traces or more steps."
  fi
  strip "$dir"
  echo "Wrote $(find "$dir" -name '*.itf.json' | wc -l | tr -d ' ') traces of $steps steps to $dir"
}

# scenarios FILE MODULE FOLDER
scenarios() {
  local file=$1 main=$2 dir="$OUT/$3" output f
  rm -rf "$dir"
  mkdir -p "$dir"
  if ! output=$(quint test "$file" --main="$main" --seed="$SEED" \
    --out-itf="$dir/{test}.itf.json" 2>&1); then
    echo "$output"
    fail "$dir" "$main: quint test failed"
  fi
  for f in "$dir"/*.itf.json; do
    if [[ $(jq '.vars | length' "$f") == 0 ]]; then
      rm "$f"
    elif [[ $(jq '.vars | any(. == "lastCall" or endswith("::lastCall"))' "$f") != true ]]; then
      fail "$dir" "$main: $(basename "$f") has no lastCall variable, so the replay cannot read its actions."
    fi
  done
  strip "$dir"
  echo "Wrote $(find "$dir" -name '*.itf.json' | wc -l | tr -d ' ') scenario traces to $dir"
}

# One line for each replayed instance, and for each test module to replay:
# generate Queue.qnt QueueCap3 queue
# generate HashMap.qnt HashMapSmall hashmap 20 60
# scenarios HashMap_test.qnt HashMap_test hashmap-scenarios
