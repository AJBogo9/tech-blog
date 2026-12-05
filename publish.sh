#!/bin/bash
set -e
taliesin build site

# No script goes on the pages: analytics is the edge count below, which needs
# no consent because nothing runs on the reader's device.

# Pages advanced mode: _worker.js counts each page request at the edge, and
# _routes.json keeps static files away from it.
cp _edge/_worker.js _edge/_routes.json site/_site/

cd site/_site
# Deploy internals (publish.sh, requirements.txt, _infra/) live above site/, so
# taliesin build cannot see them: the layout is the guarantee, not this list.
# Kept as belt-and-suspenders in case a stray copy ever lands inside site/.
rm -rf infra _infra _beacon _edge publish.sh requirements.txt .venv

# Taliesin names every file in _assets/ after a hash of its content, so a changed file is
# a new URL and a cached copy can never go stale. Without this, Cloudflare Pages caches
# them for 4 hours and then makes a returning reader revalidate each one.
printf '/_assets/*\n  Cache-Control: public, max-age=31536000, immutable\n' > _headers

# Chrome fetches top Google results ahead of a click through Google's prefetch
# proxy, and the edge count cannot tell such a fetch from a click. This file
# turns the proxy away, so a reader from Google arrives as an ordinary page
# request and counts once.
mkdir -p .well-known
printf '[{"user_agent":"prefetch-proxy","disallow":true}]\n' > .well-known/traffic-advice
printf '/.well-known/traffic-advice\n  Content-Type: application/trafficadvice+json\n' >> _headers

# Addresses Google still had indexed from the Quarto site (Search Console, May to
# September 2026) and that now 404. Taliesin skips files whose names start with an
# underscore, so the redirect list is written here like _headers.
printf '%s\n' \
  '/posts/2026-03-KL-divergence/ /posts/KL-divergence/ 301' \
  '/posts/2026-03-KL-divergence /posts/KL-divergence/ 301' \
  '/cv / 301' \
  '/cv.html / 301' \
  '/cv.pdf / 301' > _redirects

git init
git remote add origin $(git -C ../.. remote get-url origin)
git checkout -b cf-pages
git add -A
git commit -m "deploy $(date)"
git push -f origin cf-pages
cd ../..
rm -rf site/_site/.git
