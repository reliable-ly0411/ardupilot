#!/usr/bin/env bash
set -euo pipefail
helper=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/sync_source.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
git init -q -b downstream
git config user.name 'Synthetic test'
git config user.email 'test@example.test'
mkdir -p .github/workflows
printf 'shared\n' > source.txt
printf 'base\n' > .github/workflows/keep.yml
git add .; git commit -qm initial
base=$(git rev-parse HEAD)
git switch -qc upstream
printf 'upstream first\n' > source.txt
printf 'unwanted\n' > .github/workflows/new.yml
printf 'unwanted\n' > .github/workflows/keep.yml
mkdir -p .github/release_policy
printf 'unwanted\n' > .github/release_policy/run.sh
git add .; git commit -qm upstream1
source1=$(git rev-parse HEAD)
git switch -q downstream
mkdir -p .github/release_policy
printf 'our policy\n' > .github/release_policy/run.sh
git rm -q .github/workflows/keep.yml
printf 'ours\n' > local.txt
git add .; git commit -qm downstream1
down1=$(git rev-parse HEAD)
out=$(bash "$helper" "$source1" "$base")
test "$(git rev-parse HEAD)" = "$down1"
test "$(git show -s --format=%P "$out")" = "$down1"
! git merge-base --is-ancestor "$source1" "$out"
git diff --quiet "$down1" "$out" -- .github/workflows .github/release_policy local.txt
test "$(git show "$out:source.txt")" = 'upstream first'
test "$(git show -s --format='%(trailers:key=Upstream-Source-SHA,valueonly)' "$out")" = "$source1"
git merge -q --ff-only "$out"
test "$(bash "$helper" "$source1" "$base")" = "$out"
git switch -q upstream
printf 'upstream second\n' > source.txt
git add .; git commit -qm upstream2
source2=$(git rev-parse HEAD)
git switch -q downstream
out2=$(bash "$helper" "$source2" "$base")
test "$(git show -s --format=%P "$out2")" = "$out"
test "$(git show "$out2:source.txt")" = 'upstream second'
git diff --quiet "$out" "$out2" -- .github/workflows .github/release_policy
git merge -q --ff-only "$out2"
if bash "$helper" "$source1" "$base"; then exit 1; fi
printf 'ours conflicting\n' > source.txt
git add .; git commit -qm localconflict
before=$(git rev-parse HEAD)
git switch -q upstream
printf 'upstream conflicting\n' > source.txt
git add .; git commit -qm upstream3
source3=$(git rev-parse HEAD)
git switch -q downstream
if bash "$helper" "$source3" "$base"; then exit 1; fi
test "$(git rev-parse HEAD)" = "$before"
test -z "$(git status --porcelain)"
printf '%s\n' 'PASS initial/next sync, same-SHA noop, no imported workflow history, protected trees, no ref/index changes, upstream rewind and source conflict'
