import Foundation

public extension NotificationDTO {
    var isUnread: Bool {
        readAt == nil
    }

    func markingRead(at date: Date = Date()) -> NotificationDTO {
        guard readAt == nil else { return self }
        return NotificationDTO(
            id: id,
            chatId: chatId,
            kind: kind,
            title: title,
            body: body,
            readAt: date,
            createdAt: createdAt
        )
    }
}

/// Deterministic ordering and realtime insertion rules for in-app notifications.
/// Matches `GET /api/v1/notifications`: unread first, then newest `createdAt` first within each group.
public enum NotificationListOrder {
    public static func sorted(_ notifications: [NotificationDTO]) -> [NotificationDTO] {
        var seen: Set<String> = []
        var deduplicated: [NotificationDTO] = []
        deduplicated.reserveCapacity(notifications.count)
        for item in notifications where seen.insert(item.id).inserted {
            deduplicated.append(item)
        }

        return deduplicated.sorted { lhs, rhs in
            if lhs.isUnread != rhs.isUnread {
                return lhs.isUnread
            }
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt > rhs.createdAt
            }
            return lhs.id < rhs.id
        }
    }

    /// Inserts or replaces a realtime `notification.created` item and keeps unread-first, newest-first order.
    /// If the stored notification with the same ID is already read, preserves its read state against
    /// a stale unread creation payload.
    public static func inserting(
        _ notification: NotificationDTO,
        into existing: [NotificationDTO]
    ) -> [NotificationDTO] {
        let stored = existing.first { $0.id == notification.id }
        let incoming = if let stored, !stored.isUnread, notification.isUnread {
            stored
        } else {
            notification
        }
        var filtered = existing.filter { $0.id != notification.id }
        filtered.insert(incoming, at: 0)
        return sorted(filtered)
    }

    public static func markingRead(
        ids: Set<String>,
        in existing: [NotificationDTO],
        at date: Date = Date()
    ) -> [NotificationDTO] {
        guard !ids.isEmpty else { return existing }
        let updated = existing.map { item in
            ids.contains(item.id) ? item.markingRead(at: date) : item
        }
        return sorted(updated)
    }
}

/// Batches notification IDs for `POST /api/v1/notifications/read` (server cap: 200 IDs per request).
public enum NotificationBatcher {
    public static let maxReadBatchSize = 200

    public static func chunkIds(
        _ ids: [String],
        maxBatchSize: Int = maxReadBatchSize
    ) -> [[String]] {
        let clampedSize = max(1, maxBatchSize)
        var seen: Set<String> = []
        var unique: [String] = []
        unique.reserveCapacity(ids.count)
        for id in ids where !id.isEmpty && seen.insert(id).inserted {
            unique.append(id)
        }
        guard !unique.isEmpty else { return [] }

        var batches: [[String]] = []
        var start = 0
        while start < unique.count {
            let end = min(start + clampedSize, unique.count)
            batches.append(Array(unique[start..<end]))
            start = end
        }
        return batches
    }
}
