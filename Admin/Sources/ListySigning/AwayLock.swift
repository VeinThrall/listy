import Foundation

/// Locks once you've been in other apps for a while, whether or not you come back.
@MainActor
public final class AwayLock {
    private let limit: TimeInterval
    private let lock: @MainActor () -> Void
    private var leftAt: Date?
    private var waiting: Task<Void, Never>?

    public init(after limit: TimeInterval, lock: @escaping @MainActor () -> Void) {
        self.limit = limit
        self.lock = lock
    }

    public func left() {
        waiting?.cancel()
        leftAt = Date()
        waiting = Task { [weak self, limit = self.limit] in
            // (Cancelled when you're back in time.)
            guard (try? await Task.sleep(for: .seconds(limit))) != nil, !Task.isCancelled else { return }
            self?.lock()
        }
    }

    public func back() {
        waiting?.cancel()
        waiting = nil
        // (The Mac may have been asleep, and you're here before the wait noticed.)
        if let leftAt, Date().timeIntervalSince(leftAt) >= limit { lock() }
        leftAt = nil
    }
}
