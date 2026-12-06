---
name: sync-marketplace
description: Merge upstream Spree (spree/spree main) into Connect Market's main (cnt-ai-corp/connect-marketplace), resolve conflicts, check, push, and keep upstream workflows switched off. Use when the user says "sync marketplace", "sync with upstream", "pull Spree changes", "обнови из upstream", "синхронизируй маркетплейс", or the weekly "Upstream sync" issue is open.
---

# Sync Connect Market with upstream Spree

Connect Market is our fork of Spree. All work — ours and upstream's — lives on `main` of `cnt-ai-corp/connect-marketplace`. Upstream comes in by **merge**, never rebase: `main` is shared and already deployed, so its history must not be rewritten.

## Remotes

| Remote | Repository |
| --- | --- |
| `origin` | `cnt-ai-corp/connect-marketplace` — ours, push here |
| `upstream` | `spree/spree` — read only, never push |

Set them up if missing:

```bash
git remote add upstream https://github.com/spree/spree.git   # if absent
git remote set-url origin https://github.com/cnt-ai-corp/connect-marketplace.git
```

## What is ours

Our changes stay in their own paths so merges rarely conflict:

- `deploy/connect-market/` — image, compose, Caddy, server app
- `.github/workflows/connect-*.yml` — deploy and upstream check
- `.claude/skills/sync-marketplace/` — this skill

A Connect Market feature inside `spree/` or `packages/` is fine, but it is the one place conflicts will come from. Keep such edits small and note them in the merge commit.

## Steps

1. **Start clean.** `git status` must be clean and you must be on `main`. Then `git fetch origin upstream` and `git pull --ff-only origin main`.
2. **See what is coming.** `git log --oneline main..upstream/main | wc -l` and `git diff --stat main...upstream/main -- spree/*/db/migrate`. Note new migrations: they run on the next deploy.
3. **Merge.** `git merge --no-ff upstream/main -m "Merged upstream Spree $(git rev-parse --short upstream/main)"`.
   Do not push upstream's tags (`v*`) to `origin`: our release tags are `market-v*`.
4. **Resolve conflicts**, if any:
   - in upstream-owned files, take upstream and re-apply our change on top;
   - in our paths, keep ours;
   - `pnpm-lock.yaml`: take upstream's, then `pnpm install` to regenerate.
   Summarise each resolution in the merge commit body.
5. **Refresh the server lockfile** when any `*.gemspec` or `spree/common_spree_dependencies.rb` changed. Our Gemfile reads the gems from this monorepo, and the lockfile must match them. Regenerate it in Ruby 4 (the version in `deploy/connect-market/server/.ruby-version`), from the repository root:
   ```bash
   docker run --rm -v "$PWD:/src" -w /src/deploy/connect-market/server ruby:$(cat deploy/connect-market/server/.ruby-version)-slim \
     sh -c 'apt-get update -qq && apt-get install -y -qq git >/dev/null && bundle lock --add-platform x86_64-linux aarch64-linux'
   ```
   With no Docker locally, run it on the marketplace server (`ssh marketplace`; see the deploy README). Commit the new `Gemfile.lock`.
6. **Check the image builds.** If anything under `spree/`, `packages/`, the lockfiles or `deploy/` changed, build it: `docker build -f deploy/connect-market/Dockerfile .`. Then run `pnpm test:changed` for our own feature code (not for upstream code — upstream's CI covers that).
7. **Push.** `git push origin main`.
8. **Switch off new upstream workflows.** Upstream may have added files under `.github/workflows/`. In this fork only `connect-*.yml` may run:
   ```bash
   gh api repos/cnt-ai-corp/connect-marketplace/actions/workflows --paginate \
     --jq '.workflows[] | select(.state=="active") | select(.path|test("^\\.github/workflows/connect-")|not) | .id' |
     xargs -r -n1 gh workflow disable -R cnt-ai-corp/connect-marketplace
   ```
9. **Close the drift issue.** Run `gh workflow run connect-upstream-check.yml -R cnt-ai-corp/connect-marketplace`. It closes the issue once `main` has caught up.
10. **Release, if asked.** A deploy is a GitHub Release with a `market-v*` tag, for example `gh release create market-v2026.12.06 -R cnt-ai-corp/connect-marketplace --target main --generate-notes`. The `Connect Market deploy` workflow builds the image and ships it to market.cnt.me. Watch it with `gh run watch`.

## Report

Tell the user:
- how many upstream commits came in;
- any new migrations;
- the conflicts and how you resolved them;
- whether the lockfile changed;
- the pushed commit;
- the release and deploy status, if you made one.
