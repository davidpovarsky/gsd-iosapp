# Evidence archive

This repository holds product code, tests and real documentation only.
Agent evidence, validation captures, QA run outputs and logs are stored outside the code repository.

| | |
|---|---|
| Enforcement date | 2026-12-21 |
| Branch | `source-integrity/gsd-f798ad97` |
| Parent commit | `00fe8cc4c191146530662f95e4821caefed8778e` |
| Files offloaded | 322 (20,750,510 bytes) |
| Server archive | `/mnt/development/projects/agent-evidence/repo-offload-20261221/gsd-iosapp/source-integrity__gsd-f798ad97/evidence.tar.zst` |
| Archive SHA256 | `eb8124abe7e95ef00fdfa954fb09ae45543814efc0aaf073710c14d665f161c5` |
| Manifest | `/mnt/development/projects/agent-evidence/repo-offload-20261221/gsd-iosapp/source-integrity__gsd-f798ad97/MANIFEST.tsv` |

Restore any offloaded file: `git checkout 00fe8cc4c191146530662f95e4821caefed8778e -- <path>` (history is unchanged), or extract the archive.

Files referenced by code, scripts, CI workflows, Xcode/SPM/build manifests or agent instructions,
team docs (`ai-team`), license/provenance files, top-level guides and every path that exists in the
upstream project are kept in place.

New evidence and logs: write them to `/mnt/development/projects/agent-evidence/gsd-iosapp/<task>/` or to the
untracked `.reports/` folder of your worktree, and reference them from Asana by path and SHA256.
`.gitignore` and `.github/workflows/evidence-hygiene-guard.yml` (on both `pull_request` and `push`) enforce this.

See [`CODE_ATLAS.md`](CODE_ATLAS.md) and `.github/code-atlas/current/` for the live repository catalog.
