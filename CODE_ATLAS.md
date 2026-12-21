# GSD · ניהול משימות

<!-- code-atlas-live-sync-20261221 -->
## קטלוג חי לענף הנוכחי (`docs/gsd-workspace-lifetime-evidence-naama-c82b4f9b`)

- **מאגר:** `davidpovarsky/gsd-iosapp` · **ענף:** `docs/gsd-workspace-lifetime-evidence-naama-c82b4f9b` · **בסיס מסונכרן:** `74cf842f2753` · **תאריך סנכרון:** `2026-12-21`
- **סה״כ נתיבים במעקב (אחרי ניקיון):** `1,047` · **תיקיות קוד:** `70`
- **קבצי הקטלוג החי:** [תיקיות מימוש](.github/code-atlas/current/MODULES.md) · [עץ מלא](.github/code-atlas/current/TREE.txt) · [מפתח נתיבים](.github/code-atlas/current/paths.tsv) · [הצהרות קוד](.github/code-atlas/current/symbols.tsv)
- **כללי נקיות וראיות:** [`EVIDENCE_ARCHIVE.md`](EVIDENCE_ARCHIVE.md) · [`.github/workflows/evidence-hygiene-guard.yml`](.github/workflows/evidence-hygiene-guard.yml)

### עץ ברמה העליונה (docs/gsd-workspace-lifetime-evidence-naama-c82b4f9b)

```text
  .agents/  (3)
  .claude/  (3)
  .github/  (4)
  .gitignore
  .impeccable/  (1)
  AGENTS.md
  Acceptance/  (8)
  App/  (132)
  CLAUDE.md
  CODE_ATLAS.md
  DEMOS.md
  Design/  (57)
  EVIDENCE_ARCHIVE.md
  ExportOptions-Mac.plist
  ExportOptions.plist
  GSD.xcodeproj/  (6)
  GSDKit/  (400)
  HanlinSDK.lock.json
  LICENSE
  PRODUCT.md
  Packages/  (32)
  README.md
  ScreenshotTests/  (26)
  ShareExtension/  (7)
  THIRD_PARTY_NOTICES.md
  Watch/  (14)
  WatchShared/  (1)
  WatchWidgets/  (8)
  Widgets/  (10)
  bridge/  (4)
  cloud/  (57)
  coding-standards.md
  docs/  (110)
  plugins/  (5)
  project.yml
  screenshots/  (39)
  scripts/  (68)
  skills-lock.json
  social-posts-2.1.0.txt
  spec.md
  tasks/  (5)
  video/  (28)
  whatsnew.txt
```

### התפלגות נתיבים (docs/gsd-workspace-lifetime-evidence-naama-c82b4f9b)

| סוג משוער | כמות | דוגמאות |
|---|---:|---|
| בדיקות | 308 | `Acceptance/GSDHanlinConversationAdmissionTests.swift` · `Acceptance/GSDHanlinLauncherPlacementTests.swift` |
| מימוש | 259 | `Acceptance/GSDHanlinConversationAdmissionSyncFixture.swift` · `Acceptance/GSDWorkspaceMutationAdmissionBaselineFixture.swift` |
| תיעוד | 131 | `.agents/skills/add-component/SKILL.md` · `.agents/skills/build-feature/SKILL.md` |
| משאבים ונכסים | 125 | `.claude/skills/build-feature` · `.claude/skills/explore-recipes` |
| מסכים וממשק | 88 | `.claude/skills/add-component` · `App/Archive/ArchiveListView.swift` |
| שירותים וליבה | 58 | `App/Auth/KeychainTokenStore.swift` · `App/Auth/ProviderSignInButtonLabel.swift` |
| מודלים וחוזים | 52 | `GSDKit/Sources/GSDModel/AnalyticsEngine.swift` · `GSDKit/Sources/GSDModel/AnalyticsSummary.swift` |
| בנייה וכלים | 26 | `.github/workflows/evidence-hygiene-guard.yml` · `.github/workflows/gsd-apple-readiness.yml` |
<!-- /code-atlas-live-sync-20261221 -->

[תיקיות מימוש](.github/code-atlas/MODULES.md) · [עץ מלא](.github/code-atlas/TREE.txt) · [מפתח נתיבים](.github/code-atlas/paths.tsv) · [הצהרות נבחרות](.github/code-atlas/symbols.tsv)

**בחירת גרסה** · המדריך להלן מתייחס לענף ברירת המחדל `main`. לפני עריכה השוו את ענף העבודה ואת מזהה הגרסה. המפה מתעדת את מבנה הפרויקט ואינה מעניקה הרשאות כתיבה.

**davidpovarsky/gsd-iosapp** · [עץ הגרסה](https://github.com/davidpovarsky/gsd-iosapp/tree/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/) · 1,116 נתיבים

`main` · `f49934cb7e0b3f7e9b6aea677608f963f61c8e3d`

מקור ההשוואה — [vscarpenter/gsd-iosapp](https://github.com/vscarpenter/gsd-iosapp/tree/e41dfad2c08a0c049ce80037cec9dff7a4640dd4) · e41dfad2c08a0c049ce80037cec9dff7a4640dd4

## משימה לדוגמה · הצגת שדה משימה במטריצה

| תפקיד | מקום בעץ | דוגמה או הצהרה | השוואת הדוגמה |
|---|---|---|---|
| ישויות | [`GSDKit/Sources/GSDModel`](https://github.com/davidpovarsky/gsd-iosapp/tree/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDModel) | [`GSDKit/Sources/GSDModel/Task.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDModel/Task.swift) [Task](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDModel/Task.swift#L5) | זהה למקור |
| אחסון | [`GSDKit/Sources/GSDStore`](https://github.com/davidpovarsky/gsd-iosapp/tree/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDStore) | [`GSDKit/Sources/GSDStore/TaskStore.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDStore/TaskStore.swift) [TaskStore](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDStore/TaskStore.swift#L90) | נתיב משותף שהשתנה |
| תמונת מצב | [`GSDKit/Sources/GSDSnapshot`](https://github.com/davidpovarsky/gsd-iosapp/tree/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDSnapshot) | [`GSDKit/Sources/GSDSnapshot/ShareOutboxStore.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDSnapshot/ShareOutboxStore.swift) [ShareOutboxStore](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDSnapshot/ShareOutboxStore.swift#L7) | זהה למקור |
| תצוגה | [`App/Matrix`](https://github.com/davidpovarsky/gsd-iosapp/tree/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/App/Matrix) | [`App/Matrix/MatrixView.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/App/Matrix/MatrixView.swift) [MatrixView](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/App/Matrix/MatrixView.swift#L6) | זהה למקור |
| בדיקות | [`GSDKit/Tests`](https://github.com/davidpovarsky/gsd-iosapp/tree/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Tests) | [`GSDKit/Tests/GSDSyncTests/JWTTests.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Tests/GSDSyncTests/JWTTests.swift) [JWTTests](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Tests/GSDSyncTests/JWTTests.swift#L6) | זהה למקור |

בדקו משימה ישנה ללא השדה ועריכה חוזרת אחרי סנכרון. לממשק משותף בדקו קודם את task-visualization-kit.

## איפה משלבים שינוי

| תפקיד | מקום בעץ | דוגמה או הצהרה | השוואת הדוגמה |
|---|---|---|---|
| חוזי תעבורה | [`GSDKit/Sources/GSDWire`](https://github.com/davidpovarsky/gsd-iosapp/tree/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDWire) | [`GSDKit/Sources/GSDWire/JWT.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDWire/JWT.swift) [base64urlDecode](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDWire/JWT.swift#L31) | זהה למקור |
| סנכרון | [`GSDKit/Sources/GSDSync`](https://github.com/davidpovarsky/gsd-iosapp/tree/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDSync) | [`GSDKit/Sources/GSDSync/LWW.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDSync/LWW.swift) [LWW](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDSync/LWW.swift#L7) | זהה למקור |
| עריכה | [`App/Editor`](https://github.com/davidpovarsky/gsd-iosapp/tree/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/App/Editor) | [`App/Editor/DueDateFields.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/App/Editor/DueDateFields.swift) [DueDateFields](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/App/Editor/DueDateFields.swift#L7) | זהה למקור |
| ניווט | [`App/Routing`](https://github.com/davidpovarsky/gsd-iosapp/tree/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/App/Routing) | [`App/Routing/QuickActions.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/App/Routing/QuickActions.swift) [QuickAction](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/App/Routing/QuickActions.swift#L4) | נתיב משותף שהשתנה |
| חיבור עוזר | [`Packages/GSDHanlinAgent`](https://github.com/davidpovarsky/gsd-iosapp/tree/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/Packages/GSDHanlinAgent) | [`Packages/GSDHanlinAgent/Package.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/Packages/GSDHanlinAgent/Package.swift)  | ללא התאמה במקור |

הטבלה מתארת סדר בדיקה מומלץ. הדוגמאות בתיקיות הן נקודות עיון. התאימו את השינוי למחלקה או לממשק הקיימים לאחר בדיקת הקריאות והבעלות.

## לפני כתיבה ובדיקות

1. בדקו את הענף ואת השינויים המקומיים. קראו את הוראות המאגר והוראות התיקיות החלות על הקובץ. [`AGENTS.md`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/AGENTS.md)
2. השוו את שורות היעד למקור ולהיסטוריה. שמרו את קוד המקור ואת החוזים הקיימים. הרחבה מקומית שייכת לשכבת הפורק. נתיב חדש או שונה אינו הוכחת בעלות.
3. ודאו שהקובץ נכלל ביעד, בחבילה או ברישום הנכון. [`video/package.json`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/video/package.json) · [`GSDKit/Package.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Package.swift) · [`GSD.xcodeproj/project.pbxproj`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSD.xcodeproj/project.pbxproj) · [`Packages/GSDHanlinAgent/Package.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/Packages/GSDHanlinAgent/Package.swift)
4. התחילו בבדיקה הקרובה לפעולה, שחזרו את המקרה המקורי והוסיפו מקרה גבול. [`GSDKit/Tests`](https://github.com/davidpovarsky/gsd-iosapp/tree/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Tests) · [`bridge/server.test.mjs`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/bridge/server.test.mjs) · [`cloud/test_cloud_e2e.py`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/cloud/test_cloud_e2e.py) · [`cloud/test_backup_acceptance.py`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/cloud/test_backup_acceptance.py) · [`ScreenshotTests/SavedFlowTests.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/ScreenshotTests/SavedFlowTests.swift)
5. ודאו שההפרש כולל רק את השינוי שלכם. תעדו גרסה, קבצים ובדיקות בפועל.

```sh
git status --short --branch
git rev-parse HEAD
git log -5 --oneline -- "GSDKit/Sources/GSDModel"
git diff --check
```

## עץ ברמה העליונה

```text
  .agents/  (3)
  .claude/  (3)
  .github/  (3)
  .impeccable/  (1)
  AGENTS.md
  App/  (115)
  Design/  (57)
  GSD.xcodeproj/  (6)
  GSDKit/  (325)
  Packages/  (11)
  ScreenshotTests/  (14)
  ShareExtension/  (7)
  Watch/  (14)
  WatchShared/  (1)
  WatchWidgets/  (8)
  Widgets/  (10)
  bridge/  (4)
  cloud/  (23)
  docs/  (380)
  plugins/  (5)
  screenshots/  (39)
  scripts/  (38)
  tasks/  (4)
  video/  (28)
```

## אינדקס לפי שמות ונתיבים

| סוג משוער | כמות | דוגמאות |
|---|---:|---|
| בנייה וכלים | 63 | [`Packages/GSDHanlinAgent/Package.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/Packages/GSDHanlinAgent/Package.swift) · [`project.yml`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/project.yml) |
| בדיקות | 235 | [`GSDKit/Tests/GSDSyncTests/JWTTests.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Tests/GSDSyncTests/JWTTests.swift) · [`GSDKit/Tests/GSDSyncTests/LWWTests.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Tests/GSDSyncTests/LWWTests.swift) |
| מימוש נוסף | 153 | [`App/Editor/DueDateFields.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/App/Editor/DueDateFields.swift) · [`GSDKit/Sources/GSDSync/LWW.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDSync/LWW.swift) |
| מסכים ותצוגה | 41 | [`App/Matrix/MatrixView.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/App/Matrix/MatrixView.swift) · [`App/Matrix/TaskCardView.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/App/Matrix/TaskCardView.swift) |
| מצב ובקרים | 15 | [`GSDKit/Sources/GSDStore/TaskStore.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDStore/TaskStore.swift) · [`GSDKit/Sources/GSDSnapshot/ShareOutboxStore.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDSnapshot/ShareOutboxStore.swift) |
| ניווט ופעולות | 9 | [`App/Routing/QuickActions.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/App/Routing/QuickActions.swift) · [`App/Routing/DeepLinkHandoff.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/App/Routing/DeepLinkHandoff.swift) |
| רכיבי ממשק | 16 | [`Widgets/GSDWidgetBundle.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/Widgets/GSDWidgetBundle.swift) · [`Widgets/TodaysFocusEntry.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/Widgets/TodaysFocusEntry.swift) |
| שירותים וגישור | 9 | [`GSDKit/Sources/GSDSync/AuthService.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDSync/AuthService.swift) · [`bridge/server.mjs`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/bridge/server.mjs) |
| מודלים וחוזים | 11 | [`Watch/WatchModel.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/Watch/WatchModel.swift) · [`cloud/gateway/task-domain.mjs`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/cloud/gateway/task-domain.mjs) |
| אחסון ונתונים | 9 | [`GSDKit/Sources/GSDStore/TaskRepository.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDStore/TaskRepository.swift) · [`GSDKit/Sources/GSDStore/TrashRepository.swift`](https://github.com/davidpovarsky/gsd-iosapp/blob/f49934cb7e0b3f7e9b6aea677608f963f61c8e3d/GSDKit/Sources/GSDStore/TrashRepository.swift) |

העץ משקף את גרסת המקור שלפני הוספת המדריך. הסיווג האוטומטי הוא כלי איתור. סימוני ההצהרות נלקחו מסריקה טקסטואלית של קובצי מפתח לפי מזהה Git. היקף הבדיקות במדריך הוא המלצה בלבד.
