#!/usr/bin/env bash
# Usage: bash verify-witness.sh FILE MODULE TEST OBSERVATION TRACE SEED
# Put `// quint-mbd: witness MODULE` in the scenario module to give the
# temporary copy a safe place to insert a run that asserts the real predicate.
# The scenario must end with `.expect(...)`: a `.fail()` step leaves a state
# with no variables, and no assertion can read the observation after it.
set -euo pipefail
file=$1 module=$2 test_name=$3 observation=$4 trace=$5 seed=$6
for name in "$module" "$test_name" "$observation"; do
  [[ $name =~ ^[a-zA-Z_][a-zA-Z_0-9]*$ ]] || { echo "Invalid Quint name: $name" >&2; exit 2; }
done
if jq -e '.states[-1] | del(."#meta") | length == 0' "$trace" >/dev/null; then
  echo "$test_name ends with a .fail() step, so $observation cannot be read at its end." \
    "Map $observation to a scenario that ends with .expect(...)" >&2
  exit 1
fi
copy=$(mktemp "$(dirname "$file")/.quint-witness.XXXXXX")
work=''
trap 'rm -f "$copy"; if [[ -n $work ]]; then rm -rf "$work"; fi' EXIT
work=$(mktemp -d "${TMPDIR:-/tmp}/quint-witness.XXXXXX")
if ! awk -v marker="// quint-mbd: witness $module" -v test_name="$test_name" -v observation="$observation" '
  { line = $0; sub(/^[[:space:]]*/, "", line) }
  line == marker { print "  run quintMbdWitness = " test_name ".expect(" observation ")"; count++ }
  { print }
  END { exit count != 1 }
' "$file" > "$copy"; then
  echo "$file: expected one witness marker for $module" >&2
  exit 1
fi
if ! result=$(quint test "$copy" --main="$module" --seed="$seed" --match='^quintMbdWitness$' \
    --out-itf="$work/{test}.itf.json" 2>&1); then
  echo "$result" >&2
  echo "$test_name does not witness $observation" >&2
  exit 1
fi
# The run that proved the predicate must be the run used for replay.
jq -cS '{vars, states}' "$trace" > "$work/expected"
jq -cS '{vars, states}' "$work/quintMbdWitness.itf.json" > "$work/actual"
if ! cmp -s "$work/expected" "$work/actual"; then
  echo "$test_name: run witnessing $observation differs from the replay trace" >&2
  exit 1
fi
