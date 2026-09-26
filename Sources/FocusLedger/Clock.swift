import Combine
import Foundation

/// Publishes the passing wall-clock time while a timer phase is live.
///
/// Countdown displays observe `now` through this object instead of through the
/// app model, so a ticking timer invalidates only the ring and the menu bar
/// rather than every view observing the model.
@MainActor
final class Clock: ObservableObject {
    @Published private(set) var now = Date()

    /// Whether the current moment is worth publishing; consulted on each fire.
    var isLive: @MainActor () -> Bool = { false }
    /// Runs after each published tick; timer-expiry recovery lives here.
    var onTick: @MainActor () -> Void = {}

    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        // Countdown displays resolve to whole seconds, so one tick per second
        // suffices; expiry recovery may therefore trail the deadline by up to
        // a second (the scheduled notification still fires on time).
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Publishes the current moment immediately, so a phase that just went
    /// live displays from a fresh time instead of the last live tick.
    func refreshNow() {
        now = Date()
    }

    private func tick() {
        guard isLive() else { return }
        now = Date()
        onTick()
    }
}
