# Evidence archive

This repository holds product code, tests and real documentation only.
Agent evidence, validation captures, QA run outputs and logs are stored outside the code repository.

| | |
|---|---|
| Enforcement date | 2026-12-21 |
| Branch | `main` |
| Parent commit | `31347bcd97a82110ff7c501f4722e8c2706c14d8` |
| Files offloaded | 295 (20,635,310 bytes) |
| Server archive | `/mnt/development/projects/agent-evidence/repo-offload-20261221/gsd-iosapp/main/evidence.tar.zst` |
| Archive SHA256 | `f4103225749b2d3b38204fe05d461ad07c08c7a984251a366523692086b42e16` |
| Manifest | `/mnt/development/projects/agent-evidence/repo-offload-20261221/gsd-iosapp/main/MANIFEST.tsv` |

Restore any offloaded file: `git checkout 31347bcd97a82110ff7c501f4722e8c2706c14d8 -- <path>` (history is unchanged), or extract the archive.

Files referenced by code, scripts, CI workflows, Xcode/SPM/build manifests or agent instructions,
team docs (`ai-team`), license/provenance files, top-level guides and every path that exists in the
upstream project are kept in place.

New evidence and logs: write them to `/mnt/development/projects/agent-evidence/gsd-iosapp/<task>/` or to the
untracked `.reports/` folder of your worktree, and reference them from Asana by path and SHA256.
`.gitignore` and `.github/workflows/evidence-hygiene-guard.yml` (on both `pull_request` and `push`) enforce this.

See [`CODE_ATLAS.md`](CODE_ATLAS.md) and `.github/code-atlas/current/` for the live repository catalog.
