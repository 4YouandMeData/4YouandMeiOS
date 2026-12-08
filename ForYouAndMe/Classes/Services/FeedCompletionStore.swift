//
//  FeedCompletionStore.swift
//  ForYouAndMe
//
//  FUAM-4568 (FUAM-4124): remembers, on this device, which tasks the participant completed and
//  until when each task was valid (`to`). The empty Feed shows "all caught up" (state A) while any
//  remembered task is still valid, "nothing yet" (state B) otherwise. Client-side only, no API call.
//  Persisted in UserDefaults, scoped to the logged-in user, cleared on logout.
//

import Foundation

final class FeedCompletionStore {

    struct Entry: Codable, Equatable {
        let taskId: String
        let expiresAt: Date
    }

    private struct Payload: Codable {
        let userId: String
        var entries: [Entry]
    }

    private let defaults: UserDefaults
    private let key: String
    private let userId: () -> String?
    private let now: () -> Date
    private let lock = NSLock()
    /// `to` of every task seen in a feed/task response, so a completion sent by task id can be
    /// recorded with its expiry. In-memory: every flow starts from a freshly fetched `Feed`.
    private var knownExpiries: [String: Date] = [:]

    init(defaults: UserDefaults = .standard,
         key: String = "fyam_feed_completion_store",
         userId: @escaping () -> String?,
         now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.key = key
        self.userId = userId
        self.now = now
    }

    /// Remembers the expiry of each fetched task.
    func remember(feeds: [Feed]) {
        self.lock.lock()
        defer { self.lock.unlock() }
        feeds.forEach { self.knownExpiries[$0.id] = $0.toDate }
    }

    /// Records a successful completion of a task fetched earlier. Unknown task (no `to`): ignored.
    func recordCompletion(taskId: String) {
        self.lock.lock()
        let expiresAt = self.knownExpiries[taskId]
        self.lock.unlock()
        guard let expiresAt = expiresAt else { return }
        self.record(taskId: taskId, expiresAt: expiresAt)
    }

    func record(taskId: String, expiresAt: Date) {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard let userId = self.userId() else { return }
        var entries = self.activeEntries(forUserId: userId).filter { $0.taskId != taskId }
        entries.append(Entry(taskId: taskId, expiresAt: expiresAt))
        self.write(Payload(userId: userId, entries: entries.filter { $0.expiresAt > self.now() }))
    }

    /// True when a completion recorded for the current user is still valid. Prunes expired entries.
    var hasActiveCompletion: Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        // No user yet: nothing to show, but keep what is stored (only an id mismatch wipes it).
        guard let userId = self.userId() else { return false }
        let entries = self.activeEntries(forUserId: userId)
        if entries != self.storedPayload()?.entries {
            self.write(Payload(userId: userId, entries: entries))
        }
        return !entries.isEmpty
    }

    /// Stored entries for tests and diagnostics (unpruned).
    var storedEntries: [Entry] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.storedPayload()?.entries ?? []
    }

    func clear() {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.knownExpiries = [:]
        self.defaults.removeObject(forKey: self.key)
    }

    // MARK: - Private (call with the lock held)

    private func activeEntries(forUserId userId: String) -> [Entry] {
        guard let payload = self.storedPayload(), payload.userId == userId else { return [] }
        let now = self.now()
        return payload.entries.filter { $0.expiresAt > now }
    }

    private func storedPayload() -> Payload? {
        guard let data = self.defaults.data(forKey: self.key) else { return nil }
        return try? JSONDecoder().decode(Payload.self, from: data)
    }

    private func write(_ payload: Payload) {
        if payload.entries.isEmpty {
            self.defaults.removeObject(forKey: self.key)
        } else if let data = try? JSONEncoder().encode(payload) {
            self.defaults.set(data, forKey: self.key)
        }
    }
}
