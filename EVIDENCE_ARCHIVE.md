# Evidence archive

This repository holds product code, tests and real documentation only.
Agent evidence, validation captures, QA run outputs and logs are stored outside the code repository.

| | |
|---|---|
| Enforcement date | 2026-12-21 |
| Branch | `feat/gsd-live-visual-dashboard-5ddbb-20261204` |
| Parent commit | `65e0edbff9c2e79f76c39ffa4887b5ffbcd7a4fa` |
| Files offloaded | 615 (22,561,190 bytes) |
| Server archive | `/mnt/development/projects/agent-evidence/repo-offload-20261221/gsd-iosapp/feat__gsd-live-visual-dashboard-5ddbb-20261204/evidence.tar.zst` |
| Archive SHA256 | `5f9f6812bfffcc827f938f9a70fcdb9a7e2b45b2e63a0189bf8e9436a0287a74` |
| Manifest | `/mnt/development/projects/agent-evidence/repo-offload-20261221/gsd-iosapp/feat__gsd-live-visual-dashboard-5ddbb-20261204/MANIFEST.tsv` |

Restore any offloaded file: `git checkout 65e0edbff9c2e79f76c39ffa4887b5ffbcd7a4fa -- <path>` (history is unchanged), or extract the archive.

Files referenced by code, scripts, CI workflows, Xcode/SPM/build manifests or agent instructions,
team docs (`ai-team`), license/provenance files, top-level guides and every path that exists in the
upstream project are kept in place.

New evidence and logs: write them to `/mnt/development/projects/agent-evidence/gsd-iosapp/<task>/` or to the
untracked `.reports/` folder of your worktree, and reference them from Asana by path and SHA256.
`.gitignore` and `.github/workflows/evidence-hygiene-guard.yml` (on both `pull_request` and `push`) enforce this.

See [`CODE_ATLAS.md`](CODE_ATLAS.md) and `.github/code-atlas/current/` for the live repository catalog.
