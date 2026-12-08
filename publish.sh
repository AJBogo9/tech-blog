#!/bin/bash
set -e

# Copy into <site-dir>/_assets/ every _assets file the new build lacks, taken from the
# commits on <ref> that were live at any time in the last <days> days: the commits
# inside the window plus the newest one before it (it stayed live until the next
# deploy). A reader shown a cached page can still ask for its old hashed assets.
# Run inside the blog repo. Nothing is checked out; files are read with git show.
keep_recent_assets() {
  local site=$1 ref=$2 days=$3
  local cutoff commit ct name seen_old=0
  cutoff=$(( $(date +%s) - days * 86400 ))
  while read -r commit ct; do
    if (( ct < cutoff )); then
      (( seen_old )) && break
      seen_old=1
    fi
    while IFS= read -r -d '' name; do
      [[ -e "$site/$name" ]] && continue
      mkdir -p "$site/_assets"
      git show "$commit:$name" > "$site/$name"
      echo "kept $name"
    done < <(git ls-tree -r -z --name-only "$commit" -- _assets/)
  done < <(git log --format='%H %ct' "$ref")
}

# _headers and _redirects. Pages joins duplicate header values, so the asset rules
# detach the page value with "! Cache-Control" before setting their own.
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

# Commit <site-dir> on top of the remote cf-pages head and push it, no force. The
# commit is built in the blog repo's own object store with a temporary index, so
# nothing is checked out and the repo's index is untouched. Run inside the blog repo.
deploy_commit() {
  local site=$1 remote=$2 parent="" idx tree commit
  if git ls-remote --exit-code --heads "$remote" cf-pages > /dev/null; then
    git fetch "$remote" cf-pages
    parent=$(git rev-parse FETCH_HEAD)
  fi
  idx=$(mktemp -u)
  # -f: the repo's ignore rules must not decide what gets deployed
  GIT_INDEX_FILE=$idx git --work-tree="$site" add -A -f
  tree=$(GIT_INDEX_FILE=$idx git write-tree)
  rm -f "$idx"
  if [[ -n $parent ]]; then
    commit=$(git commit-tree "$tree" -p "$parent" -m "deploy $(date)")
  else
    commit=$(git commit-tree "$tree" -m "deploy $(date)")
  fi
  git push "$remote" "$commit:refs/heads/cf-pages"
}

main() {
  taliesin build site
  # Deploy internals (publish.sh, requirements.txt, _infra/) live above site/, so
  # taliesin build cannot see them: the layout is the guarantee, not this list.
  # Kept as belt-and-suspenders in case a stray copy ever lands inside site/.
  (cd site/_site && rm -rf infra _infra _beacon _edge publish.sh requirements.txt .venv)
  write_headers site/_site
  write_redirects site/_site
  git fetch origin cf-pages || true
  git rev-parse -q --verify origin/cf-pages > /dev/null \
    && keep_recent_assets site/_site origin/cf-pages 7
  deploy_commit "$PWD/site/_site" origin
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
