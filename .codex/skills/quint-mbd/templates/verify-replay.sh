#!/usr/bin/env bash
# Usage: bash verify-replay.sh MANIFEST TEST_COMMAND [ARGS...]
# The replay driver records one file per successful trace, under the receipt
# directory, named from the trace's path relative to the manifest directory.
set -euo pipefail
[[ $# -ge 2 ]] || { echo 'Usage: verify-replay.sh MANIFEST TEST_COMMAND [ARGS...]' >&2; exit 2; }
manifest=$1
shift
[[ -s $manifest ]] || { echo "Missing or empty replay manifest: $manifest" >&2; exit 1; }
QUINT_REPLAY_ROOT=$(cd "$(dirname "$manifest")" && pwd -P)
work=$(mktemp -d "${TMPDIR:-/tmp}/quint-receipts.XXXXXX")
trap 'rm -rf "$work"' EXIT
QUINT_RECEIPTS="$work/replayed"
mkdir "$QUINT_RECEIPTS"
export QUINT_REPLAY_ROOT QUINT_RECEIPTS
LC_ALL=C sort "$manifest" > "$work/expected"
"$@"
(cd "$QUINT_RECEIPTS" && find . -type f | sed 's|^\./||' | LC_ALL=C sort) > "$work/actual"
if ! diff -u -L 'expected traces' -L 'replayed traces' "$work/expected" "$work/actual"; then
  echo 'Quint replay receipts do not match the manifest' >&2
  exit 1
fi
echo "Verified $(wc -l < "$work/actual" | tr -d ' ') Quint replay receipts"
