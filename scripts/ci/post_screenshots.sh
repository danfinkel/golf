#!/bin/bash
# Publishes the acceptance screenshots for a pull request and posts (or
# updates) one PR comment that shows them.
#
#   post_screenshots.sh <screenshot dir> <PR number> <head sha> <outcome>
#
# Images go to the ci-screenshots branch under pr-<number>/, and the comment
# links them by commit, so an old comment keeps showing its own images.
# Needs GH_TOKEN and GITHUB_REPOSITORY; runs on GitHub's Linux runners.
set -euo pipefail
shots="$1"; pr="$2"; head_sha="$3"; outcome="$4"
repo="$GITHUB_REPOSITORY"
branch="ci-screenshots"
marker="<!-- acceptance-screenshots -->"
run_url="${GITHUB_SERVER_URL:-https://github.com}/$repo/actions/runs/${GITHUB_RUN_ID:-}"

work="$(mktemp -d)"
git -C "$work" init -q
git -C "$work" config user.name "github-actions[bot]"
git -C "$work" config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git -C "$work" remote add origin "https://x-access-token:${GH_TOKEN}@github.com/${repo}.git"
if git -C "$work" fetch -q --depth 1 origin "$branch" 2>/dev/null; then
  git -C "$work" checkout -q -B "$branch" FETCH_HEAD
else
  git -C "$work" checkout -q --orphan "$branch"
  printf '# CI screenshots\n\nAcceptance test screenshots posted on pull requests. Written by CI; safe to delete.\n' > "$work/README.md"
fi

dir="pr-$pr"
rm -rf "${work:?}/$dir"
mkdir -p "$work/$dir"
shopt -s nullglob
files=("$shots"/*.png "$shots"/*.jpg)
for f in "${files[@]}"; do cp "$f" "$work/$dir/"; done
git -C "$work" add -A
git -C "$work" commit -q -m "Screenshots for #$pr at ${head_sha:0:7}" || true
for attempt in 1 2 3; do
  if git -C "$work" push -q origin "$branch"; then break; fi
  # Another PR pushed first: replay this commit on top of it.
  git -C "$work" fetch -q --depth 1 origin "$branch"
  git -C "$work" rebase -q FETCH_HEAD || { git -C "$work" rebase --abort; exit 1; }
done
commit="$(git -C "$work" rev-parse HEAD)"

case "$outcome" in
  success) status="✅ Build, unit tests and acceptance tests passed" ;;
  failure) status="❌ Something failed. Open the run for the log; any failure screenshots are below" ;;
  *)       status="⚠️ The run ended as **$outcome**" ;;
esac

{
  echo "$marker"
  echo "### Acceptance screenshots"
  echo
  echo "$status on \`${head_sha:0:7}\` · [run]($run_url)"
  echo
  if [ "${#files[@]}" -eq 0 ]; then
    echo "_No screenshots: the tests didn't get far enough to take any._"
  else
    echo "<table><tr>"
    i=0
    for f in "${files[@]}"; do
      name="$(basename "$f")"
      label="$(echo "${name%.*}" | sed -E 's/^[0-9]+-//; s/-/ /g')"
      url="https://raw.githubusercontent.com/$repo/$commit/$dir/$name"
      echo "<td align=\"center\" valign=\"top\"><a href=\"$url\"><img src=\"$url\" width=\"180\"></a><br><sub>$label</sub></td>"
      i=$((i + 1))
      if [ $((i % 4)) -eq 0 ]; then echo "</tr><tr>"; fi
    done
    echo "</tr></table>"
  fi
} > "$work/comment.md"

existing="$(gh api "repos/$repo/issues/$pr/comments?per_page=100" \
  --jq "[.[] | select(.body | startswith(\"$marker\"))][0].id // empty")"
if [ -n "$existing" ]; then
  gh api -X PATCH "repos/$repo/issues/comments/$existing" -F body=@"$work/comment.md" > /dev/null
  echo "Updated comment $existing"
else
  gh api -X POST "repos/$repo/issues/$pr/comments" -F body=@"$work/comment.md" > /dev/null
  echo "Posted a new comment"
fi
