import Foundation

/// Keeps only the latest pending snapshot while an earlier write is running.
/// The lock protects pending work; the serial queue orders all disk writes.
public final class CoalescingAppDataWriter: @unchecked Sendable {
    private let store: any AppDataStoring
    private let onError: @Sendable (Error) -> Void
    private let queue = DispatchQueue(label: "focus-ledger.save", qos: .utility)
    private let lock = NSLock()
    private let delay: TimeInterval
    private var pending: AppData?
    private var isScheduled = false

    public init(
        store: any AppDataStoring,
        delay: TimeInterval = 0.15,
        onError: @escaping @Sendable (Error) -> Void = { _ in }
    ) {
        self.store = store
        self.delay = delay
        self.onError = onError
    }

    public func save(_ data: AppData, immediately: Bool = false) {
        lock.lock()
        pending = data
        let shouldSchedule = !isScheduled
        isScheduled = true
        lock.unlock()

        if immediately {
            queue.async { self.drain() }
        } else if shouldSchedule {
            queue.asyncAfter(deadline: .now() + delay) { self.drain() }
        }
    }

    /// Used on application termination so the final snapshot reaches disk.
    public func flush() {
        queue.sync { drain() }
    }

    private func drain() {
        lock.lock()
        let snapshot = pending
        pending = nil
        isScheduled = false
        lock.unlock()
        guard let snapshot else { return }
        do {
            try store.save(snapshot)
        } catch {
            onError(error)
        }
    }
}
