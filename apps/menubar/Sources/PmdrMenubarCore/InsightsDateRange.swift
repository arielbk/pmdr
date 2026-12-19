import Foundation

/// An inclusive `pmdr log --from … --to …` request, as yyyy-MM-dd day keys.
public struct InsightsDateRange: Equatable, Sendable {
    public let from: String
    public let to: String

    public init(from: String, to: String) {
        self.from = from
        self.to = to
    }
}
