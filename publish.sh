#!/bin/bash
set -e

# Copy into <site-dir>/_assets/ every _assets file the new build lacks, taken from the
# deploy commits on <ref> that were live at any time in the last <days> days: the
# commits dated inside the window plus the newest one before it (it stayed live until
# the next deploy). A reader shown a cached page can still ask for its old hashed
# assets. From each commit it keeps only the files that commit's build wrote, which
# deploy_commit lists in the message under "built:"; a commit without that list (a
# deploy made before it existed) contributes its whole _assets tree. Without this a
# file kept once would be carried into every later tree and never expire.
# Run inside the blog repo. Nothing is checked out; files are read with git show.
keep_recent_assets() {
  local site=$1 ref=$2 days=$3
  local cutoff log commit ct best="" best_ct=-1 selected="" msg names name
  # +300: a page can be served max-age=300 after the deploy that replaced it
  cutoff=$(( $(date +%s) - days * 86400 - 300 ))
  log=$(git log --date-order --format='%H %ct' "$ref") || return 1
  while read -r commit ct; do
    if (( ct >= cutoff )); then
      selected+="$commit"$'\n'
    elif (( ct > best_ct )); then
      best=$commit best_ct=$ct
    fi
  done <<< "$log"
  [[ -n $best ]] && selected+="$best"$'\n'
  while read -r commit; do
    [[ -n $commit ]] || continue
    msg=$(git show -s --format=%B "$commit") || return 1
    if grep -qx 'built:' <<< "$msg"; then
      names=$(awk 'f; /^built:$/{f=1}' <<< "$msg")
    else
      names=$(git ls-tree -r --name-only "$commit" -- _assets/) || return 1
    fi
    while read -r name; do
      [[ $name == _assets/* ]] || continue
      [[ -e "$site/$name" ]] && continue
      mkdir -p "$(dirname "$site/$name")"
      git show "$commit:$name" > "$site/$name" || return 1
      echo "kept $name"
    done <<< "$names"
  done <<< "$selected"
}

# _headers and _redirects. Pages joins duplicate header values, so the asset rules
# detach the page value with "! Cache-Control" before setting their own.
# Files under /vendor/ are immutable for a year: an edit to a vendored file must go in
# a new folder name (the folder is the version), never under the old one.
write_headers() {
  printf '%s\n' \
    '/*' \
    '  Cache-Control: public, max-age=300, stale-while-revalidate=604800' \
    '/_assets/*' \
    '  ! Cache-Control' \
    '  Cache-Control: public, max-age=31536000, immutable' \
    '/vendor/*' \
    '  ! Cache-Control' \
    '  Cache-Control: public, max-age=31536000, immutable' > "$1/_headers"
}

# Addresses Google still had indexed from the Quarto site (Search Console, May to
# September 2026) and that now 404. Taliesin skips files whose names start with an
# underscore, so the redirect list is written here like _headers.
write_redirects() {
  printf '%s\n' \
    '/posts/2026-03-KL-divergence/ /posts/KL-divergence/ 301' \
    '/posts/2026-03-KL-divergence /posts/KL-divergence/ 301' \
    '/cv / 301' \
    '/cv.html / 301' \
    '/cv.pdf / 301' > "$1/_redirects"
}

# Succeed when <index.html> holds a <script type="speculationrules"> whose JSON has a
# "prerender" key. A Taliesin older than the instant-site branch builds without it.
has_prerender_rule() {
  grep -o '<script type="speculationrules">[^<]*</script>' "$1" 2> /dev/null \
    | grep -q '"prerender"'
}

# Print the sha of the remote cf-pages head after fetching it, or nothing when the
# remote has no such branch. Any other failure (network, auth) fails the call.
remote_head() {
  local remote=$1 rc=0
  git ls-remote --exit-code --heads "$remote" refs/heads/cf-pages > /dev/null || rc=$?
  if (( rc == 2 )); then
    return 0
  elif (( rc != 0 )); then
    echo "cannot read $remote: git ls-remote exited $rc" >&2
    return 1
  fi
  git fetch -q "$remote" refs/heads/cf-pages || return 1
  git rev-parse FETCH_HEAD
}

# Commit <site-dir> on top of <parent> (empty for a first deploy) and push it to the
# remote's cf-pages, no force. <built> is the newline-separated list of _assets files
# the build wrote, recorded in the message for keep_recent_assets. The commit is built
# in the blog repo's own object store with a temporary index, so nothing is checked
# out and the repo's index is untouched. Run inside the blog repo.
deploy_commit() {
  local site=$1 remote=$2 built=$3 parent=${4:-} idxdir tree commit
  local args=()
  idxdir=$(mktemp -d) || return 1
  # shellcheck disable=SC2064
  trap "rm -rf '$idxdir'" RETURN
  # -f: the repo's ignore rules must not decide what gets deployed
  GIT_INDEX_FILE=$idxdir/index git --work-tree="$site" add -A -f || return 1
  tree=$(GIT_INDEX_FILE=$idxdir/index git write-tree) || return 1
  [[ -n $parent ]] && args=(-p "$parent")
  commit=$(git commit-tree "$tree" "${args[@]}" \
    -m "deploy $(date)" -m "built:"$'\n'"$built") || return 1
  git push "$remote" "$commit:refs/heads/cf-pages"
}

main() {
  local parent built
  taliesin build site
  if ! has_prerender_rule site/_site/index.html; then
    echo "refusing to deploy: site/_site/index.html has no speculationrules script with a" >&2
    echo '"prerender" key. The taliesin on PATH is older than the instant-site branch.' >&2
    echo "Merge that branch, let the launcher rebuild, and run publish.sh again." >&2
    return 1
  fi
  # Deploy internals (publish.sh, requirements.txt, _infra/) live above site/, so
  # taliesin build cannot see them: the layout is the guarantee, not this list.
  # Kept as belt-and-suspenders in case a stray copy ever lands inside site/.
  (cd site/_site && rm -rf infra _infra _beacon _edge publish.sh requirements.txt .venv)
  write_headers site/_site
  write_redirects site/_site
  # what the build wrote, taken before retention adds old files
  built=$(cd site/_site && find _assets -type f 2> /dev/null | LC_ALL=C sort)
  parent=$(remote_head origin)
  if [[ -n $parent ]]; then
    keep_recent_assets site/_site "$parent" 7
  fi
  deploy_commit "$PWD/site/_site" origin "$built" "$parent"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
