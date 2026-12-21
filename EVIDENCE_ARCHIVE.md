# Evidence archive

This repository holds product code, tests and real documentation only.
Agent evidence, validation captures, QA run outputs and logs are stored outside the code repository.

| | |
|---|---|
| Enforcement date | 2026-12-21 |
| Branch | `integration/gsd-completion-ffe07f-20261204` |
| Parent commit | `95f4bf6b5fed93f3115a15ba55c48f36733e2fed` |
| Files offloaded | 617 (22,581,683 bytes) |
| Server archive | `/mnt/development/projects/agent-evidence/repo-offload-20261221/gsd-iosapp/integration__gsd-completion-ffe07f-20261204/evidence.tar.zst` |
| Archive SHA256 | `53f81e0b8eec4d9d00b7eea911265d5249db01280cc9347bb95641ef55f6c94c` |
| Manifest | `/mnt/development/projects/agent-evidence/repo-offload-20261221/gsd-iosapp/integration__gsd-completion-ffe07f-20261204/MANIFEST.tsv` |

Restore any offloaded file: `git checkout 95f4bf6b5fed93f3115a15ba55c48f36733e2fed -- <path>` (history is unchanged), or extract the archive.

Files referenced by code, scripts, CI workflows, Xcode/SPM/build manifests or agent instructions,
team docs (`ai-team`), license/provenance files, top-level guides and every path that exists in the
upstream project are kept in place.

New evidence and logs: write them to `/mnt/development/projects/agent-evidence/gsd-iosapp/<task>/` or to the
untracked `.reports/` folder of your worktree, and reference them from Asana by path and SHA256.
`.gitignore` and `.github/workflows/evidence-hygiene-guard.yml` (on both `pull_request` and `push`) enforce this.

See [`CODE_ATLAS.md`](CODE_ATLAS.md) and `.github/code-atlas/current/` for the live repository catalog.
