#!/bin/bash
# tests for publish.sh: keep_recent_assets, remote_head, deploy_commit and the prerender
# guard, in scratch repos only. Run: bash publish.test.sh
set -u
here="$(cd "$(dirname "$0")" && pwd)"
publish="$here/publish.sh"
scratch=/tmp/claude-1000/s/011285684154/scratchpad/publish-test
rm -rf "${scratch:?}"
mkdir -p "$scratch"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

# sourcing a script without the main guard would run a real deploy
if ! grep -q 'BASH_SOURCE\[0\]' "$publish"; then
  echo "FAIL publish.sh has no main guard, not sourcing it"
  exit 1
fi
# shellcheck disable=SC1090
source "$publish"
set +e

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
days_ago() { date -d "$1 days ago" '+%Y-%m-%dT%H:%M:%S%z'; }

# newrepo <name>: a scratch repo on cf-pages with a bare remote called origin
newrepo() {
  git init -q --bare "$scratch/$1-remote.git"
  git init -q -b cf-pages "$scratch/$1"
  cd "$scratch/$1" || exit 2
  git remote add origin "$scratch/$1-remote.git"
}
# mk <days-ago> <built|legacy> <file>...: a deploy commit. The tree keeps every earlier
# file (as a real deploy does once retention copied them in); "built" lists the new
# files in the message, "legacy" writes a plain message with no list.
mk() {
  local days=$1 kind=$2 f msg
  shift 2
  mkdir -p _assets
  for f in "$@"; do echo "$f" > "_assets/$f"; done
  git add -A
  if [ "$kind" = built ]; then
    msg="deploy"$'\n\n'"built:"
    for f in "$@"; do msg+=$'\n'"_assets/$f"; done
  else
    msg="deploy"
  fi
  GIT_AUTHOR_DATE="$(days_ago "$days")" GIT_COMMITTER_DATE="$(days_ago "$days")" git commit -q -m "$msg"
}
tree_of() { git --git-dir="$1" rev-parse "$2^{tree}"; }

# case 1: retention reads only what each live commit built; a carried file expires
newrepo r1
mk 12 built ancient.css
mk 10 built mid.css
mk 3 built old.css
git push -q origin cf-pages
site="$scratch/site1"
mkdir -p "$site/_assets"
echo NEW > "$site/_assets/old.css"
echo fresh > "$site/_assets/new.js"
keep_recent_assets "$site" cf-pages 7 > /dev/null
check "mid.css copied (live until 3 days ago)" '[ -f "$site/_assets/mid.css" ]'
check "ancient.css not copied, though carried in the tree" '[ ! -e "$site/_assets/ancient.css" ]'
check "file the build has is unchanged" '[ "$(cat "$site/_assets/old.css")" = NEW ]'
check "new.js untouched" '[ "$(cat "$site/_assets/new.js")" = fresh ]'

# case 2: a commit message with no built list falls back to the whole tree
newrepo r2
mk 3 legacy l1.css l2.css
site="$scratch/site2"
mkdir -p "$site/_assets"
keep_recent_assets "$site" cf-pages 7 > /dev/null
check "legacy commit: whole tree copied" '[ -f "$site/_assets/l1.css" ] && [ -f "$site/_assets/l2.css" ]'

# case 3: a bad ref is an error, not a silent empty result
site="$scratch/site3"
mkdir -p "$site/_assets"
keep_recent_assets "$site" nosuchref 7 > /dev/null 2>&1
check "bad ref returns non-zero" '[ $? -ne 0 ]'

# case 4: first deploy, the remote has no cf-pages: parentless commit, push works
newrepo r4
mkdir -p "$scratch/site4/_assets"
echo page > "$scratch/site4/index.html"
echo x > "$scratch/site4/_assets/a.css"
check "remote_head on an empty remote prints nothing, succeeds" '[ -z "$(remote_head origin)" ] && remote_head origin > /dev/null'
check "remote_head on an unreadable remote fails" '! remote_head "$scratch/nonexistent.git" > /dev/null 2>&1'
deploy_commit "$scratch/site4" origin "_assets/a.css" ""
remote4="$scratch/r4-remote.git"
head4="$(git --git-dir="$remote4" rev-parse cf-pages)"
check "first deploy pushed" '[ -n "$head4" ]'
check "first deploy has no parent" '[ "$(git --git-dir="$remote4" rev-list --parents -n1 "$head4" | wc -w)" = 1 ]'
check "message lists the built files" 'git --git-dir="$remote4" log -1 --format=%B "$head4" | grep -qx "_assets/a.css"'

# case 5: deploy on top of the remote head, pushed without force
prev="$head4"
mkdir -p "$scratch/site5/_assets"
echo page2 > "$scratch/site5/index.html"
echo y > "$scratch/site5/_assets/b.css"
parent="$(remote_head origin)"
check "remote_head returns the remote head" '[ "$parent" = "$prev" ]'
deploy_commit "$scratch/site5" origin "_assets/b.css" "$parent"
new="$(git --git-dir="$remote4" rev-parse cf-pages)"
check "remote head moved" '[ "$new" != "$prev" ]'
check "new head's parent is the previous head" '[ "$(git --git-dir="$remote4" rev-parse "$new^")" = "$prev" ]'
want="$(GIT_INDEX_FILE="$scratch/ix" git --work-tree="$scratch/site5" add -A -f && GIT_INDEX_FILE="$scratch/ix" git write-tree)"
check "new head has the expected tree" '[ "$(tree_of "$remote4" "$new")" = "$want" ]'
check "repo's own index and tree untouched" '[ -z "$(git status --porcelain)" ]'

# case 6: expiry across real deploys. deploy A builds f.css; B is built 10 days ago
# and carries f.css; C is 3 days old. Retention at 7 days must not bring f.css back.
newrepo r6
mkdir -p "$scratch/s6a/_assets" "$scratch/s6b/_assets" "$scratch/s6c/_assets"
echo f > "$scratch/s6a/_assets/f.css"
echo g > "$scratch/s6b/_assets/g.css"
echo f > "$scratch/s6b/_assets/f.css"
echo h > "$scratch/s6c/_assets/h.css"
echo g > "$scratch/s6c/_assets/g.css"
mk 12 built f.css
mk 10 built g.css
mk 3 built h.css
site="$scratch/site6"
mkdir -p "$site/_assets"
keep_recent_assets "$site" cf-pages 7 > /dev/null
check "g.css kept (built by the deploy live until 3 days ago)" '[ -f "$site/_assets/g.css" ]'
check "f.css expired (only carried by that deploy)" '[ ! -e "$site/_assets/f.css" ]'

# case 7: the cutoff has 5 minutes of slack. A is replaced by B just inside the window
# edge (7 days and 2 minutes ago), so a page A served can still be served from a cache:
# A's files stay. When B is 10 minutes past the edge, A's files go.
for min in 2 10; do
  newrepo "r7-$min"
  mk 9 built a.css
  mins=$(( 7 * 1440 + min ))
  d="$(date -d "$mins minutes ago" '+%Y-%m-%dT%H:%M:%S%z')"
  echo b > _assets/b.css
  git add -A
  GIT_AUTHOR_DATE="$d" GIT_COMMITTER_DATE="$d" git commit -q -m "deploy"$'\n\n'"built:"$'\n'"_assets/b.css"
  mk 1 built c.css
  site="$scratch/site7-$min"
  mkdir -p "$site/_assets"
  keep_recent_assets "$site" cf-pages 7 > /dev/null
  if [ "$min" = 2 ]; then
    check "replaced 2 minutes past 7 days: a.css kept" '[ -f "$site/_assets/a.css" ]'
  else
    check "replaced 10 minutes past 7 days: a.css gone" '[ ! -e "$site/_assets/a.css" ]'
  fi
done

# case 8: the prerender guard
g="$scratch/guard"
mkdir -p "$g"
printf '%s' '<html><head><script type="speculationrules">{"prerender":[{"where":{"href_matches":"/*"}}]}</script></head></html>' > "$g/new.html"
printf '%s' '<html><head><script type="speculationrules">{"prefetch":[{"where":{"href_matches":"/*"}}]}</script></head></html>' > "$g/old.html"
printf '%s' '<html><head><script>var s={"prerender":1}</script></head></html>' > "$g/other.html"
printf '%s' '<html></html>' > "$g/none.html"
check "guard accepts a prerender rule" 'has_prerender_rule "$g/new.html"'
check "guard refuses a prefetch-only rule" '! has_prerender_rule "$g/old.html"'
check "guard refuses a prerender key in another script" '! has_prerender_rule "$g/other.html"'
check "guard refuses a page with no rule" '! has_prerender_rule "$g/none.html"'
check "guard refuses a missing file" '! has_prerender_rule "$g/missing.html"'

exit $fail
