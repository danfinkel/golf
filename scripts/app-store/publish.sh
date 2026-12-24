#!/bin/bash
# Replaces app-store/ on the ci-screenshots branch: publish.sh <folder>
# Needs GH_TOKEN and GITHUB_REPOSITORY.
set -euo pipefail
from="$(cd "$1" && pwd)"
work="$(mktemp -d)"
git clone -q --depth 1 --branch ci-screenshots \
  "https://x-access-token:${GH_TOKEN}@github.com/${GITHUB_REPOSITORY}.git" "$work"
cd "$work"
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
rm -rf app-store
cp -R "$from" app-store
git add -A
git diff --cached --quiet && exit 0
git commit -q -m "App Store screenshots"
for attempt in 1 2 3; do
  git push -q origin ci-screenshots && exit 0
  # A pull request's screenshots went first: replay this on top.
  git fetch -q --depth 1 origin ci-screenshots
  git rebase -q FETCH_HEAD
done
exit 1
