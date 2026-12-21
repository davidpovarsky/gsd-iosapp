# Evidence archive

This repository holds product code, tests and real documentation only.
Agent evidence, validation captures, QA run outputs and logs are stored outside the code repository.

| | |
|---|---|
| Enforcement date | 2026-12-21 |
| Branch | `docs/gsd-workspace-lifetime-evidence-naama-c82b4f9b` |
| Parent commit | `74cf842f27533a9d93dbb84ff5510a4b9142aae4` |
| Files offloaded | 1056 (39,475,499 bytes) |
| Server archive | `/mnt/development/projects/agent-evidence/repo-offload-20261221/gsd-iosapp/docs__gsd-workspace-lifetime-evidence-naama-c82b4f9b/evidence.tar.zst` |
| Archive SHA256 | `b151b54faee63b661633d1305650f3a2ecdfb3c4095312c47999fa76ee96f15f` |
| Manifest | `/mnt/development/projects/agent-evidence/repo-offload-20261221/gsd-iosapp/docs__gsd-workspace-lifetime-evidence-naama-c82b4f9b/MANIFEST.tsv` |

Restore any offloaded file: `git checkout 74cf842f27533a9d93dbb84ff5510a4b9142aae4 -- <path>` (history is unchanged), or extract the archive.

Files referenced by code, scripts, CI workflows, Xcode/SPM/build manifests or agent instructions,
team docs (`ai-team`), license/provenance files, top-level guides and every path that exists in the
upstream project are kept in place.

New evidence and logs: write them to `/mnt/development/projects/agent-evidence/gsd-iosapp/<task>/` or to the
untracked `.reports/` folder of your worktree, and reference them from Asana by path and SHA256.
`.gitignore` and `.github/workflows/evidence-hygiene-guard.yml` (on both `pull_request` and `push`) enforce this.

See [`CODE_ATLAS.md`](CODE_ATLAS.md) and `.github/code-atlas/current/` for the live repository catalog.
