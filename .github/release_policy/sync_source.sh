#!/usr/bin/env bash
# Prepare a single-parent downstream source snapshot without updating any refs.
set -euo pipefail
export LC_ALL=C
[[ "$#" == 2 && "$1" =~ ^[0-9a-f]{40}$ && "$2" =~ ^[0-9a-f]{40}$ ]] ||
  { echo 'Expected full upstream and initial-baseline commits.' >&2; exit 1; }
upstream=$(git rev-parse --verify "$1^{commit}")
downstream=$(git rev-parse --verify HEAD)
base=$(git log --first-parent --format='%(trailers:key=Upstream-Source-SHA,valueonly)' "$downstream" | awk 'NF && !seen++')
if [[ -z "$base" ]]; then
  base=$2
  git merge-base --is-ancestor "$base" "$downstream" ||
    { echo 'Initial baseline is not in downstream history; review required.' >&2; exit 1; }
fi
[[ "$base" =~ ^[0-9a-f]{40}$ ]] && git merge-base --is-ancestor "$base" "$upstream" ||
  { echo 'Previously recorded upstream commit is not in the current upstream history; review required.' >&2; exit 1; }
if [[ "$base" == "$upstream" ]]; then
  printf '%s\n' "$downstream"
  exit
fi

temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
policy_paths=(.github/workflows .github/release_policy)
filtered=$(
  export GIT_INDEX_FILE="$temp/index"
  git -c core.sparseCheckout=false read-tree "$upstream"
  git rm --cached -qrf --ignore-unmatch -- "${policy_paths[@]}"
  for path in "${policy_paths[@]}"; do
    if git cat-file -e "$base:$path" 2>/dev/null; then
      git -c core.sparseCheckout=false restore --source="$base" --staged -- "$path"
    fi
  done
  git write-tree
)
# Two local-only synthetic children with the same explicit parent force the
# intended merge base even after the first single-parent downstream import.
local_tree=$(git rev-parse "$downstream^{tree}")
left=$(git commit-tree "$local_tree" -p "$base" -m 'Downstream tree for source merge')
right=$(git commit-tree "$filtered" -p "$base" -m 'Filtered upstream tree for source merge')
if ! git -c merge.renames=false merge-tree --write-tree "$left" "$right" >"$temp/result"; then
  tail -n +2 "$temp/result" >&2
  echo 'Source conflict: no ref updated; review required.' >&2
  exit 1
fi
IFS= read -r merged <"$temp/result"
git diff --quiet "$downstream" "$merged" -- "${policy_paths[@]}" ||
  { echo 'Managed policy tree changed; no ref updated.' >&2; exit 1; }
git commit-tree "$merged" -p "$downstream" -m "Sync upstream source ${upstream:0:12}" \
  -m "Upstream-Source-SHA: $upstream"
