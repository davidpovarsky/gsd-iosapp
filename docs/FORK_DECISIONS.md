# Fork decisions

Deliberate differences from upstream and the reasons for them. Read this before
changing or reverting existing behavior. Started with the upstream merge of
2026-12-22 (`5a025ec79d`); earlier decisions are not collected here.

## Erase uses the server's atomic reset
- **What:** erasing data keeps our atomic server reset, plus upstream's `accountAccepted` check. Upstream's per-record erase is not used.
- **Why:** our recovery tests require the reset; the original design reason is not recorded.
- **If undone:** `DatasetResetRecoveryTests` and `eraseStillDeletesEveryRecordOfAConfirmedAccount` fail.

## An externally replaced token raises `sessionChanged`
- **What:** our session lease stays. A token replaced by another writer is not silently adopted by the running request; the next request uses it.
- **Why:** a running request must not continue under a different session.
- **If undone:** `aTokenSavedByAnotherWriterKeepsTheSessionForTheNextRequest` fails.

## Importing a backup never drops a task because its id is taken
- **What:** Merge keeps the local copy and adds the backup's copy under a new id. Replace refuses a backup that lists one id in two tables. Upstream drops the colliding row instead.
- **Why:** this fork's existing import tests require it, and no task is lost.
- **Cost:** merging your own backup can leave duplicate archived or trashed rows.
- **If undone:** `aMergeKeepsTheLocalCopyAndAddsTheBackupsUnderANewID` and `aReplaceRefusesABackupThatListsOneIdInTwoTables` fail.
- **Open:** the owner has not yet chosen between this and upstream's rule.
