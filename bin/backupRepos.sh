#!/bin/bash
set -e

echo "Repo backup starting at $(date)"

export DOCUMENTS=$HOME/Documents
export ARCHIVE=$DOCUMENTS/Archive/Code/git

# Every repo of these GitHub owners gets a mirror, except forks. To back up a
# fork, or a repo of another owner, clone it into the archive by hand.
owners=(channingwalton Omnear)

if [[ ! -d $ARCHIVE ]]; then
  echo "Repo backup FAILED: no archive at $ARCHIVE" >&2
  exit 1
fi

# GIT mirrors created with git clone --mirror https://github.com/lancewalton/treelog.git
# Update every mirror even when one fails, then report the failures.
# The list arrives on fd 3 so a fetch that reads stdin cannot consume it.
total=0
failed=()
mirrored=
while IFS= read -r -d '' repo <&3; do
  total=$((total + 1))
  mirrored+=$(git -C "$repo" config --get remote.origin.url || true)$'\n'
  git -C "$repo" remote update || failed+=("$repo")
done 3< <(find "$ARCHIVE" -name "*.git" -type d -print0)

# Reduce each GitHub URL to owner/name, to compare with the list from gh.
mirrored=$(sed -E 's#^(https://|ssh://git@|git@)github\.com[:/]##; s#(\.git)?/?$##' <<< "$mirrored")

# Mirror the repos that have no mirror yet. Never write to a path that exists.
added=0
for owner in "${owners[@]}"; do
  if ! repos=$(gh repo list "$owner" --source --limit 1000 --json nameWithOwner --jq '.[].nameWithOwner'); then
    failed+=("$owner (could not list the repos on GitHub)")
    continue
  fi
  while IFS= read -r repo <&3; do
    if [[ -z $repo ]] || grep -Fxiq -- "$repo" <<< "$mirrored"; then
      continue
    fi
    mirror=$ARCHIVE/${repo#*/}.git
    if [[ -e $mirror ]]; then
      failed+=("$repo (not mirrored: $mirror is a different repo)")
    elif git clone --mirror "https://github.com/$repo.git" "$mirror"; then
      added=$((added + 1))
    else
      failed+=("$repo (could not clone)")
    fi
  done 3<<< "$repos"
done

if (( ${#failed[@]} > 0 )); then
  echo "Repo backup FAILED at $(date), ${#failed[@]} problem(s):" >&2
  printf '  %s\n' "${failed[@]}" >&2
  exit 1
fi

echo "Repo backup Complete at $(date): $total repos updated, $added added"
