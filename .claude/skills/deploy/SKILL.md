---
name: deploy
description: Run the blog's deploy ritual: render the site and push site/_site to the cf-pages branch for Cloudflare Pages. Use when the user wants to publish, deploy, or ship the blog live.
---

# Deploy the blog

The site is a Taliesin static build hosted on Cloudflare Pages (CNAME → andreasbogossian.com). Deployment is scripted in `publish.sh`, which renders the site and pushes `site/_site/` as one commit on top of the remote `cf-pages` head, without force.

## Preflight (do this first)

1. **Confirm intent.** Deploying is outward-facing and pushes a branch. Confirm the user wants to publish now unless they already said so explicitly.
2. **Check the working tree** with `git status`. If there are uncommitted source changes, surface them — the user likely wants those committed (with their approval) before the rendered output reflects them.
3. **Recommend a local check** if anything substantive changed: `taliesin preview site` to eyeball rendering before shipping.

## Deploy

Run the existing script from the repo root:

```bash
./publish.sh
```

It runs `taliesin build site` and refuses to go on unless `site/_site/index.html` has a `speculationrules` script with a `"prerender"` key (an older Taliesin on PATH lacks it). It then writes `_headers`, copies in the last week of old `_assets/` from the remote `cf-pages` head, commits `site/_site/` on top of that head and pushes to `cf-pages` of the origin remote without force. Cloudflare Pages serves that branch.

The rendered sources live in `site/`; everything above it (the deploy script, `requirements.txt`, `_infra/`) is invisible to the build and cannot reach the published output.

## After

- Report the outcome faithfully: if render or push failed, show the error rather than claiming success.
- Cloudflare Pages takes a moment to build; the change is not live the instant the push returns.

## House rules

- Never commit source changes without explicit user approval (the deploy script's commit goes to `cf-pages` only, built with a temporary index, and not into your repo history).
