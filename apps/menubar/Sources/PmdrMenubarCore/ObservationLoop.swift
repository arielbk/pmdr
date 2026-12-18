import Foundation
import Observation

/// Re-runs `body` whenever any `@Observable` property it read changes — the
/// AppKit counterpart of a SwiftUI view body.
///
/// `body` runs once immediately, then again on the main actor after each change
/// to something it read (changes are coalesced into one re-run per turn). Hold
/// the returned loop for as long as the observation should live; `cancel()` or
/// deallocation stops it.
@MainActor
public final class ObservationLoop {
    private let body: @MainActor () -> Void
    private var isCancelled = false
    private var isScheduled = false

    public init(_ body: @escaping @MainActor () -> Void) {
        self.body = body
        run()
    }

    public func cancel() {
        isCancelled = true
    }

    private func run() {
        guard !isCancelled else { return }
        isScheduled = false
        withObservationTracking {
            body()
        } onChange: { [weak self] in
            // onChange fires during willSet; hop to the next main-actor turn so
            // `body` reads the new values.
            Task { @MainActor [weak self] in
                guard let self, !self.isScheduled else { return }
                self.isScheduled = true
                self.run()
            }
        }
    }
}
