# gsd-iosapp · מפת קוד וקטלוג מאגר

<!-- code-atlas-live-sync-20261221 -->
## קטלוג חי לענף הנוכחי (`source-integrity/gsd-f798ad97`)

- **מאגר:** `davidpovarsky/gsd-iosapp` · **ענף:** `source-integrity/gsd-f798ad97` · **בסיס מסונכרן:** `00fe8cc4c191` · **תאריך סנכרון:** `2026-12-21`
- **סה״כ נתיבים במעקב (אחרי ניקיון):** `949` · **תיקיות קוד:** `68`
- **קבצי הקטלוג החי:** [תיקיות מימוש](.github/code-atlas/current/MODULES.md) · [עץ מלא](.github/code-atlas/current/TREE.txt) · [מפתח נתיבים](.github/code-atlas/current/paths.tsv) · [הצהרות קוד](.github/code-atlas/current/symbols.tsv)
- **כללי נקיות וראיות:** [`EVIDENCE_ARCHIVE.md`](EVIDENCE_ARCHIVE.md) · [`.github/workflows/evidence-hygiene-guard.yml`](.github/workflows/evidence-hygiene-guard.yml)

### עץ ברמה העליונה (source-integrity/gsd-f798ad97)

```text
  .agents/  (3)
  .claude/  (3)
  .github/  (4)
  .gitignore
  .impeccable/  (1)
  AGENTS.md
  Acceptance/  (2)
  App/  (125)
  CLAUDE.md
  DEMOS.md
  Design/  (57)
  EVIDENCE_ARCHIVE.md
  ExportOptions-Mac.plist
  ExportOptions.plist
  GSD.xcodeproj/  (6)
  GSDKit/  (346)
  HanlinSDK.lock.json
  LICENSE
  PRODUCT.md
  Packages/  (26)
  README.md
  ScreenshotTests/  (21)
  ShareExtension/  (7)
  THIRD_PARTY_NOTICES.md
  Watch/  (14)
  WatchShared/  (1)
  WatchWidgets/  (8)
  Widgets/  (10)
  bridge/  (4)
  cloud/  (43)
  coding-standards.md
  docs/  (108)
  plugins/  (5)
  project.yml
  screenshots/  (39)
  scripts/  (66)
  skills-lock.json
  social-posts-2.1.0.txt
  spec.md
  tasks/  (4)
  video/  (28)
  whatsnew.txt
```

### התפלגות נתיבים (source-integrity/gsd-f798ad97)

| סוג משוער | כמות | דוגמאות |
|---|---:|---|
| בדיקות | 244 | `GSDKit/Tests/GSDModelTests/AnalyticsEngineTests.swift` · `GSDKit/Tests/GSDModelTests/AppGroupTests.swift` |
| מימוש | 235 | `Acceptance/NotificationScope/NotificationScopeAcceptance.swift` · `Acceptance/ShareAccountGeneration/SeedPendingCapture.swift` |
| תיעוד | 129 | `.agents/skills/add-component/SKILL.md` · `.agents/skills/build-feature/SKILL.md` |
| משאבים ונכסים | 122 | `.claude/skills/build-feature` · `.claude/skills/explore-recipes` |
| מסכים וממשק | 88 | `.claude/skills/add-component` · `App/Archive/ArchiveListView.swift` |
| שירותים וליבה | 54 | `App/Auth/KeychainTokenStore.swift` · `App/Auth/ProviderSignInButtonLabel.swift` |
| מודלים וחוזים | 51 | `GSDKit/Sources/GSDModel/AnalyticsEngine.swift` · `GSDKit/Sources/GSDModel/AnalyticsSummary.swift` |
| בנייה וכלים | 26 | `.github/workflows/evidence-hygiene-guard.yml` · `.github/workflows/gsd-apple-readiness.yml` |
<!-- /code-atlas-live-sync-20261221 -->

## לפני כתיבה ובדיקות

1. בדקו את הענף ואת השינויים המקומיים (`git status --short --branch` ו־`git rev-parse HEAD`).
2. קראו את `AGENTS.md` / `CLAUDE.md` ואת `EVIDENCE_ARCHIVE.md` לפני הוספת קבצים.
3. שמרו על הפרדת Upstream/Downstream; אל תשמרו ראיות, לוגים או `.xcresult` בתוך המאגר (שמרו תחת `/mnt/development/projects/agent-evidence/gsd-iosapp/` או `.reports/`).
4. ודאו שכל קובץ קוד חדש רשום ב־`Package.swift` / `.xcodeproj` / מניפסט הבנייה המתאים.
