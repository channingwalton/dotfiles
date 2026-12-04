#!/usr/bin/env bash
# Writes the Quint traces that the replay suites read, in the Informal Trace
# Format (ITF).
#
# The seed is fixed, so the same spec gives the same traces. Quint checks
# every invariant while it writes the traces, so the script fails when a spec
# breaks an invariant. The script also fails when an observation is reached
# in none of the written traces: the replay then misses that state. Give that
# instance more traces or more steps in its `generate` line.
#
# When the script fails for an instance, it deletes the traces of that
# instance, so that no rejected trace stays in the folder to commit.
#
# TRACES (default 20) and STEPS (default 40) set the defaults for every
# instance.
set -euo pipefail
cd "$(dirname "$0")"

# The test resources folder of the project, relative to this folder.
OUT=../src/test/resources/quint-traces
TRACES=${TRACES:-20}
STEPS=${STEPS:-40}

# fail FOLDER MESSAGE: delete the traces in FOLDER, then stop.
fail() {
  rm -rf "$1"
  echo "FAIL: $2"
  exit 1
}

# generate FILE MODULE FOLDER [TRACES] [STEPS]
generate() {
  local file=$1 main=$2 dir="$OUT/$3" traces=${4:-$TRACES} steps=${5:-$STEPS} output
  # Delete the old traces: a smaller run leaves old files with higher numbers.
  rm -rf "$dir"
  mkdir -p "$dir"
  if ! output=$(quint run "$file" --main="$main" --mbt --seed=1 \
    --max-steps="$steps" --max-samples="$traces" --n-traces="$traces" \
    --out-itf="$dir/trace_{seq}.itf.json" 2>&1); then
    echo "$output"
    fail "$dir" "$main: quint run failed"
  fi
  if grep -q 'observed in 0 trace' <<<"$output"; then
    grep 'observed in' <<<"$output"
    fail "$dir" "$main: the traces miss an observation. Give $main more traces or more steps."
  fi
  # Remove the creation time, so that a file changes only when its trace does.
  for f in "$dir"/*.itf.json; do
    jq -c 'del(."#meta".description, ."#meta".timestamp)' "$f" >"$f.tmp"
    mv "$f.tmp" "$f"
  done
  echo "Wrote $(find "$dir" -name '*.itf.json' | wc -l | tr -d ' ') traces of $steps steps to $dir"
}

# One line for each replayed instance:
# generate Queue.qnt QueueCap3 queue
# generate HashMap.qnt HashMapSmall hashmap 20 60
