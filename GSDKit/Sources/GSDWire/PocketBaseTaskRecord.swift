import Foundation
import GSDModel

/// The wire form of a `TimeEntry` retains the whole-minute `minutes` duration for legacy
/// consumers and carries an optional exact `endedAt` plus `notes`. Date strings use ISO-8601
/// (parsed via `WireDate`); a missing exact end identifies a legacy minute-only record.
package struct WireTimeEntry: Codable, Equatable {
    package var id: String
    package var startedAt: String
    package var minutes: Int
    /// nil means a legacy minute-only entry; empty means an explicitly running timer.
    package var endedAt: String?
    package var notes: String?
    package init(id: String, startedAt: String, minutes: Int, endedAt: String? = nil, notes: String? = nil) {
        self.id = id; self.startedAt = startedAt; self.minutes = minutes
        self.endedAt = endedAt; self.notes = notes
    }
}

/// Faithful §7.1 PocketBase `tasks` record (snake_case wire model). Date fields are raw `String`s —
/// legacy leniency lives in `WireDate`. Planned-date presence is strict: invalid nonempty input
/// must not become a clear. System `created` is omitted; `updated` is DECODE-ONLY —
/// it is the pull cursor (§7.1 cursor exception, design 2026-06-10 Fix B), never a conflict input
/// and never encoded. Decoding is DEFENSIVE: only `task_id` (the join key) is required;
/// other legacy fields default so empty-string, JSON-null, and key-absent all decode without
/// throwing (mirrors the `Task.init(from:)` lenient-decode precedent). `Subtask` is reused from
/// `GSDModel` because it already matches the §7.1 `{id,title,completed}` shape.
package struct PocketBaseTaskRecord: Codable, Equatable {
    package var id: String                 // PocketBase record id (system) — distinct from task_id
    package var taskId: String             // the app's Task.id — the join key
    package var owner: String
    package var title: String
    package var description: String
    package var urgent: Bool
    package var important: Bool
    package var quadrant: String
    package var dueDate: String
    package var completed: Bool
    package var completedAt: String
    package var recurrence: String
    package var tags: [String]
    package var subtasks: [Subtask]
    package var dependencies: [String]
    package var notificationEnabled: Bool
    package var notificationSent: Bool
    package var notifyBefore: Int?
    package var lastNotificationAt: String
    package var estimatedMinutes: Int?
    package var timeSpent: Int
    package var timeEntries: [WireTimeEntry]
    package var snoozedUntil: String
    package var clientUpdatedAt: String
    package var clientCreatedAt: String
    package var deviceId: String
    /// PocketBase's server-stamped `updated` autodate (raw wire string). Deliberately absent
    /// from `CodingKeys`, so the synthesized encoder never sends it — PB owns its system fields.
    package var updated: String
    /// `""` clears the placement on the server; nil leaves the key off, so the server keeps its value.
    package var savedAt: String? = ""
    /// Top three (spec section 5). `""` and `0` mean no pick, because PocketBase never stores a null
    /// number; nil leaves the key off, so the server keeps its value. The rank decodes as a `Double` so
    /// `TopThree.fromWire` can treat a fractional one as unset.
    package var focusDate: String? = ""
    package var focusRank: Double? = 0
    /// Absent preserves an unread document; empty explicitly clears it.
    package var richContent: String? = nil
    /// Absent is unread; JSON null and empty are a known clear; a nonempty value must parse.
    package var plannedDate: String? = nil

    enum CodingKeys: String, CodingKey {
        case id
        case taskId = "task_id"
        case owner, title, description, urgent, important, quadrant
        case dueDate = "due_date"
        case completed
        case completedAt = "completed_at"
        case recurrence, tags, subtasks, dependencies
        case notificationEnabled = "notification_enabled"
        case notificationSent = "notification_sent"
        case notifyBefore = "notify_before"
        case lastNotificationAt = "last_notification_at"
        case estimatedMinutes = "estimated_minutes"
        case timeSpent = "time_spent"
        case timeEntries = "time_entries"
        case snoozedUntil = "snoozed_until"
        case clientUpdatedAt = "client_updated_at"
        case clientCreatedAt = "client_created_at"
        case deviceId = "device_id"
        case savedAt = "saved_at"
        case focusDate = "focus_date"
        case focusRank = "focus_rank"
        case richContent = "rich_content"
        case plannedDate = "planned_date"
    }

    private enum SystemKeys: String, CodingKey { case updated }

    /// Defensive legacy decode (§7.1), plus strict represented planned-date values. `encode(to:)` stays
    /// synthesized (uses the snake_case `CodingKeys`; nil optionals are omitted via `encodeIfPresent`).
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        taskId = try c.decode(String.self, forKey: .taskId)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        owner = try c.decodeIfPresent(String.self, forKey: .owner) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        richContent = try c.decodeIfPresent(String.self, forKey: .richContent)
        urgent = try c.decodeIfPresent(Bool.self, forKey: .urgent) ?? false
        important = try c.decodeIfPresent(Bool.self, forKey: .important) ?? false
        quadrant = try c.decodeIfPresent(String.self, forKey: .quadrant) ?? ""
        dueDate = try c.decodeIfPresent(String.self, forKey: .dueDate) ?? ""
        completed = try c.decodeIfPresent(Bool.self, forKey: .completed) ?? false
        completedAt = try c.decodeIfPresent(String.self, forKey: .completedAt) ?? ""
        recurrence = try c.decodeIfPresent(String.self, forKey: .recurrence) ?? "none"
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        subtasks = try c.decodeIfPresent([Subtask].self, forKey: .subtasks) ?? []
        dependencies = try c.decodeIfPresent([String].self, forKey: .dependencies) ?? []
        notificationEnabled = try c.decodeIfPresent(Bool.self, forKey: .notificationEnabled) ?? true
        notificationSent = try c.decodeIfPresent(Bool.self, forKey: .notificationSent) ?? false
        notifyBefore = try c.decodeIfPresent(Int.self, forKey: .notifyBefore)
        lastNotificationAt = try c.decodeIfPresent(String.self, forKey: .lastNotificationAt) ?? ""
        estimatedMinutes = try c.decodeIfPresent(Int.self, forKey: .estimatedMinutes)
        timeSpent = try c.decodeIfPresent(Int.self, forKey: .timeSpent) ?? 0
        timeEntries = try c.decodeIfPresent([WireTimeEntry].self, forKey: .timeEntries) ?? []
        snoozedUntil = try c.decodeIfPresent(String.self, forKey: .snoozedUntil) ?? ""
        clientUpdatedAt = try c.decodeIfPresent(String.self, forKey: .clientUpdatedAt) ?? ""
        clientCreatedAt = try c.decodeIfPresent(String.self, forKey: .clientCreatedAt) ?? ""
        deviceId = try c.decodeIfPresent(String.self, forKey: .deviceId) ?? ""
        savedAt = try c.decodeIfPresent(String.self, forKey: .savedAt)
        // A pick of the wrong type reads as unset: a bad pick must not cost the user the task (spec 3.5).
        focusDate = (try? c.decodeIfPresent(String.self, forKey: .focusDate)) ?? nil
        focusRank = (try? c.decodeIfPresent(Double.self, forKey: .focusRank)) ?? nil
        let system = try decoder.container(keyedBy: SystemKeys.self)
        updated = try system.decodeIfPresent(String.self, forKey: .updated) ?? ""
        if c.contains(.plannedDate) {
            let raw = try c.decodeIfPresent(String.self, forKey: .plannedDate) ?? ""
            if !raw.isEmpty {
                guard let date = WireDate.parse(raw), TaskExport.isRepresentablePlannedDate(date) else {
                    throw DecodingError.dataCorruptedError(forKey: .plannedDate, in: c,
                        debugDescription: "Invalid planned_date value")
                }
            }
            plannedDate = raw
        }
    }

    /// Memberwise init (the synthesized one is suppressed by the custom `init(from:)`); used by
    /// `TaskWireMapper.toWire`.
    package init(id: String, taskId: String, owner: String, title: String, description: String,
         urgent: Bool, important: Bool, quadrant: String, dueDate: String, completed: Bool,
         completedAt: String, recurrence: String, tags: [String], subtasks: [Subtask],
         dependencies: [String], notificationEnabled: Bool, notificationSent: Bool,
         notifyBefore: Int, lastNotificationAt: String, estimatedMinutes: Int?, timeSpent: Int,
         timeEntries: [WireTimeEntry], snoozedUntil: String, clientUpdatedAt: String,
         clientCreatedAt: String, deviceId: String, updated: String = "", savedAt: String? = "",
         focusDate: String? = "", focusRank: Double? = 0, richContent: String? = nil,
         plannedDate: String? = nil) {
        self.id = id; self.taskId = taskId; self.owner = owner; self.title = title
        self.description = description; self.urgent = urgent; self.important = important
        self.quadrant = quadrant; self.dueDate = dueDate; self.completed = completed
        self.completedAt = completedAt; self.recurrence = recurrence; self.tags = tags
        self.subtasks = subtasks; self.dependencies = dependencies
        self.notificationEnabled = notificationEnabled; self.notificationSent = notificationSent
        self.notifyBefore = notifyBefore; self.lastNotificationAt = lastNotificationAt
        self.estimatedMinutes = estimatedMinutes; self.timeSpent = timeSpent
        self.timeEntries = timeEntries; self.snoozedUntil = snoozedUntil
        self.clientUpdatedAt = clientUpdatedAt; self.clientCreatedAt = clientCreatedAt
        self.deviceId = deviceId; self.updated = updated
        self.savedAt = savedAt
        self.focusDate = focusDate; self.focusRank = focusRank
        self.richContent = richContent
        self.plannedDate = plannedDate
    }
}

/// Decodes one element of an array independently, swallowing per-element errors so a single
/// malformed record yields `nil` rather than aborting the whole batch (§7.4 skip-malformed).
struct Failable<T: Decodable>: Decodable {
    let value: T?
    package init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

extension PocketBaseTaskRecord {
    /// Decode a PocketBase list payload, SKIPPING malformed records (§7.4) rather than failing the
    /// whole batch. Each element is decoded independently via `Failable`.
    package static func decodeList(_ data: Data, decoder: JSONDecoder = JSONDecoder()) throws -> [PocketBaseTaskRecord] {
        try decoder.decode([Failable<PocketBaseTaskRecord>].self, from: data).compactMap(\.value)
    }
}
