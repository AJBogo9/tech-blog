#!/usr/bin/env bash
#
# Insert the readlog consent script into every page of an already-built static
# site.
#
# This exists because Taliesin has no site-wide script injection point: its
# config schema is closed and the raw-injection keys were deliberately retired.
# So the tag is added to the built artifact, after the build and before the
# deploy. Local previews and offline copies therefore stay clean, because the
# tag only ever exists in what gets published.
#
# Source of truth: readlog/tools/inject-beacon.sh. Consumers vendor a copy.
#
# usage:
#   inject-beacon.sh <build-dir> --site <id> --endpoint <collector's /r URL>
#                    --consent <path to a.js> --reader <path to r.js>
#                    [--reader-paths <glob>]
#
# a.js and r.js are copied to the build root. Every page gets the a.js tag,
# which asks once whether reading may be measured. On pages whose path under
# the build directory matches --reader-paths (a shell pattern, default
# "posts/*/index.html") the tag also names r.js, which a.js starts after a yes.
# r.js posts to --endpoint.
#
# Requires GNU sed (for \n in the replacement).

set -euo pipefail

BUILD_DIR="${1:-}"
shift || true
SITE=""
ENDPOINT=""
CONSENT=""
READER=""
READER_PATHS=""

while [ $# -gt 0 ]; do
  case "$1" in
    --site)         SITE="${2:-}";         shift 2 ;;
    --endpoint)     ENDPOINT="${2:-}";     shift 2 ;;
    --consent)      CONSENT="${2:-}";      shift 2 ;;
    --reader)       READER="${2:-}";       shift 2 ;;
    --reader-paths) READER_PATHS="${2:-}"; shift 2 ;;
    *) echo "inject-beacon: unknown argument '$1'" >&2; exit 2 ;;
  esac
done

die() { echo "inject-beacon: $*" >&2; exit 1; }

[ -n "$BUILD_DIR" ] || die "usage: inject-beacon.sh <build-dir> --site <id> --endpoint <url> --consent <path> --reader <path> [--reader-paths <glob>]"
[ -d "$BUILD_DIR" ] || die "build directory '$BUILD_DIR' does not exist"
[ -n "$SITE" ]      || die "--site is required"
[ -n "$ENDPOINT" ]  || die "--endpoint is required"
case "$ENDPOINT" in
  */r) ;;
  *) die "--endpoint must be the collector's /r URL, got '$ENDPOINT'" ;;
esac
[ -n "$CONSENT" ]   || die "--consent is required"
[ -f "$CONSENT" ]   || die "consent file '$CONSENT' does not exist"
[ -n "$READER" ]    || die "--reader is required"
[ -f "$READER" ]    || die "reader file '$READER' does not exist"
READER_PATHS="${READER_PATHS:-posts/*/index.html}"

# every page must be able to take the tag before any is touched
mapfile -t PAGES < <(find "$BUILD_DIR" -type f -name '*.html' | sort)
[ "${#PAGES[@]}" -gt 0 ] || die "no HTML page under '$BUILD_DIR'"
READER_FILES=()
for f in "${PAGES[@]}"; do
  grep -q '</body>' "$f" || die "'$f' has no </body>, so the tag has nowhere to go"
  rel="${f#"${BUILD_DIR%/}"/}"
  # shellcheck disable=SC2053 # the pattern is meant to match
  if [[ "$rel" == $READER_PATHS ]]; then READER_FILES+=("$f"); fi
done
reader_total="${#READER_FILES[@]}"
[ "$reader_total" -gt 0 ] || die "no page under '$BUILD_DIR' matches --reader-paths '$READER_PATHS'"

cp "$CONSENT" "$BUILD_DIR/a.js"
cp "$READER" "$BUILD_DIR/r.js"

PAGE_TAG="<script defer src=\"/a.js\" data-site=\"$SITE\" data-endpoint=\"$ENDPOINT\"></script>"
READER_TAG="<script defer src=\"/a.js\" data-site=\"$SITE\" data-endpoint=\"$ENDPOINT\" data-reader=\"/r.js\"></script>"
# & and | are special in the sed replacement; the delimiter is | below.
escape() { printf '%s' "$1" | sed -e 's/[&|\\]/\\&/g'; }
PAGE_ESCAPED="$(escape "$PAGE_TAG")"
READER_ESCAPED="$(escape "$READER_TAG")"

is_reader() {
  local g
  for g in "${READER_FILES[@]}"; do [ "$g" = "$1" ] && return 0; done
  return 1
}

injected=0
skipped=0
for f in "${PAGES[@]}"; do
  if grep -q 'src="/a.js"' "$f"; then
    skipped=$((skipped + 1))
    continue
  fi
  if is_reader "$f"; then
    sed -i "s|</body>|${READER_ESCAPED}\n</body>|" "$f"
  else
    sed -i "s|</body>|${PAGE_ESCAPED}\n</body>|" "$f"
  fi
  injected=$((injected + 1))
done

# the tag must be on every page, and the reader on the matching pages and no other
carrying="$(grep -rl 'src="/a.js"' "$BUILD_DIR" --include='*.html' | wc -l | tr -d ' ')"
[ "$carrying" -eq "${#PAGES[@]}" ] || die "verification failed: $carrying of ${#PAGES[@]} HTML files carry the consent script"
reading="$(grep -rl 'data-reader=' "$BUILD_DIR" --include='*.html' | wc -l | tr -d ' ')"
[ "$reading" -eq "$reader_total" ] || die "verification failed: $reading HTML files may start the reader, but $reader_total match --reader-paths '$READER_PATHS'"

echo "inject-beacon: $carrying pages carry the consent script (injected $injected, already present $skipped), $reading of them may start the reader ('$READER_PATHS')"
echo "inject-beacon: reader endpoint=$ENDPOINT"
