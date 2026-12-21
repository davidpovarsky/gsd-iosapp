# Evidence archive

This repository holds product code, tests and real documentation only.
Agent evidence, validation captures, QA run outputs and logs are stored outside the code repository.

| | |
|---|---|
| Enforcement date | 2026-12-21 |
| Branch | `codex/rich-content-20261129` |
| Parent commit | `3056324348c5c568692f3786482f8f56544a1c3b` |
| Files offloaded | 304 (20,673,943 bytes) |
| Server archive | `/mnt/development/projects/agent-evidence/repo-offload-20261221/gsd-iosapp/codex__rich-content-20261129/evidence.tar.zst` |
| Archive SHA256 | `5461dd74f1272a993714fa0d24c9179f60f80af709144595834bcbe0e9fa8e20` |
| Manifest | `/mnt/development/projects/agent-evidence/repo-offload-20261221/gsd-iosapp/codex__rich-content-20261129/MANIFEST.tsv` |

Restore any offloaded file: `git checkout 3056324348c5c568692f3786482f8f56544a1c3b -- <path>` (history is unchanged), or extract the archive.

Files referenced by code, scripts, CI workflows, Xcode/SPM/build manifests or agent instructions,
team docs (`ai-team`), license/provenance files, top-level guides and every path that exists in the
upstream project are kept in place.

New evidence and logs: write them to `/mnt/development/projects/agent-evidence/gsd-iosapp/<task>/` or to the
untracked `.reports/` folder of your worktree, and reference them from Asana by path and SHA256.
`.gitignore` and `.github/workflows/evidence-hygiene-guard.yml` (on both `pull_request` and `push`) enforce this.

See [`CODE_ATLAS.md`](CODE_ATLAS.md) and `.github/code-atlas/current/` for the live repository catalog.
