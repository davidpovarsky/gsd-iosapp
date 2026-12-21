# Evidence archive

This repository holds product code, tests and real documentation only.
Agent evidence, validation captures, QA run outputs and logs are stored outside the code repository.

| | |
|---|---|
| Offload date | 2026-12-15 |
| Branch | `integration/gsd-history-sync-20261211-a6e3a837` |
| Last commit that still contained the offloaded files | `85be82ae7368b9ea5f4d83ab9ea0accd0ac05260` |
| Files offloaded | 932 (30,965,986 bytes) |
| Server archive | `/mnt/development/projects/agent-evidence/repo-offload-20261215/gsd-iosapp/integration__gsd-history-sync-20261211-a6e3a837/evidence.tar.zst` |
| Archive SHA256 | `618fc8327123dd74c3f3bd012cc2c9a4fef4403aff42f825a6acd200b669ceaf` |
| Manifest | `/mnt/development/projects/agent-evidence/repo-offload-20261215/gsd-iosapp/integration__gsd-history-sync-20261211-a6e3a837/MANIFEST.tsv` |

Restore a file: `git checkout 85be82ae7368b9ea5f4d83ab9ea0accd0ac05260 -- <path>` (history is unchanged), or extract the archive.

Files that are referenced by code, scripts, CI workflows, Xcode/SPM manifests or agent instructions,
team docs (`ai-team`), license/provenance files, top-level guides and every path that exists in the
upstream project were kept in place.

New evidence and logs: write them to `/mnt/development/projects/agent-evidence/<repo>/` or to the
untracked `.reports/` folder of your worktree, and reference them from Asana by path and SHA256.
`.gitignore` and `.github/workflows/evidence-hygiene-guard.yml` enforce this.

`CODE_ATLAS.md` maps describe their recorded reference versions; offloaded evidence paths listed there
are available at the commit above.

<!-- hygiene-guard-v2-20261221 -->
Guard upgraded on `2026-12-21`: `.github/workflows/evidence-hygiene-guard.yml` now enforces cleanliness on both `pull_request` and `push` (blocking new evidence/logs, `* (2).*` duplicates, and new top-level case collisions).
