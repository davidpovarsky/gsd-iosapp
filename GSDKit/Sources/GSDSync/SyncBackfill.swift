import Foundation
import GSDModel

struct RichContentBackfillConflict: Error, LocalizedError, CustomStringConvertible {
    let title: String
    var errorDescription: String? {
        String(localized: "The notes for “\(title)” differ from the cloud. Open or restore this task, then choose Use plain notes to keep these notes, or edit its rich content.")
    }
    var description: String { errorDescription! }
}

struct SyncBackfillChanged: Error, LocalizedError, CustomStringConvertible {
    var errorDescription: String? { String(localized: "A task changed while syncing. Try syncing again.") }
    var description: String { errorDescription! }
}

/// What the backfill copies onto a local row that's about to win the pull (top three spec C4-4).
/// That row goes out on the next push, so a synced field its build never read would go out empty
/// and clear the server's value (`sprint/findings/saved-at-exposure.md`).
enum SyncBackfill {
    /// `local` plus each synced field it never read, from `remote`. `TopThree.unreadFieldsToCopy`
    /// decides which ones, by the stored contract, and the corpus pins it. The gate matters: an empty
    /// field means "never read" only on a build older than the field. Pulled under its contract, it's
    /// a real Return or un-pick that may not have pushed yet. `savedAt` also needs a row that can be
    /// Saved (S-WEB-02); the pick needs no such check, because a pick on a completed or Saved row is
    /// inert. The copy keeps `updatedAt` and every other field. Nil when nothing changes.
    static func fillingUnreadFields(of local: Task, from remote: Task, storedVersion: Int) throws -> Task? {
        let copy = TopThree.unreadFieldsToCopy(storedContract: storedVersion, local: row(local), remote: row(remote))
        var filled = try fillingUnreadContent(of: local, from: remote) ?? local
        if copy.focus {
            filled.focusDate = remote.focusDate
            filled.focusRank = remote.focusRank
        }
        if copy.savedAt, SavedPlacement.canSave(local) { filled.savedAt = remote.savedAt }
        if !local.hasReadPlannedDate, remote.hasReadPlannedDate { filled.plannedDate = remote.plannedDate }
        return filled == local ? nil : filled
    }

    /// Rich content carries presence itself: unread nil, explicit plain "", or opaque JSON.
    /// This also protects a legacy backup imported after the first contract-5 pull. A document
    /// and its fallback are one content version; ambiguous newer notes require an explicit choice.
    static func fillingUnreadContent(of local: Task, from remote: Task) throws -> Task? {
        guard local.richContent == nil, let raw = remote.richContent else { return nil }
        if !raw.isEmpty, local.description != remote.description {
            throw RichContentBackfillConflict(title: local.title)
        }
        var filled = local
        filled.richContent = raw
        return filled
    }

    private static func row(_ task: Task) -> TopThree.SyncRow {
        TopThree.SyncRow(updatedAt: task.updatedAt, focusDate: task.focusDate,
                         focusRank: task.focusRank, savedAt: task.savedAt)
    }
}
