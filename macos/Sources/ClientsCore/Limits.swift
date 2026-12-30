import Foundation

/// Why something is not done, in words for the user.
public struct Refusal: Error, Equatable, LocalizedError { public let text: String; public init(_ text: String) { self.text = text }; public var errorDescription: String? { text } }

public enum Limits {
    public static let amount = Money(9_999_999_999)
    public static let contacts = 100_000, entries = 1_000_000, followUps = 200_000, deals = 50_000, links = 200_000, steps = 20, apart = 100_000
    /// Of each kind for one customer.
    public static let many = 100, attachments = 200
    public static let text = 200, note = 10_000
    /// A CSV file.
    public static let bytes = 20 * 1_048_576, lines = 100_000, columns = 100
    /// A vCard file, and the points of all pictures in it together.
    public static let cards = 100 * 1_048_576, points = 2_000_000_000
    /// The app's own file, a file with a customer, a picture as chosen, and a safe copy.
    public static let file = 600 * 1_048_576, sheet = 200 * 1_048_576, picture = 100 * 1_048_576, archive = 4_000_000_000
    public static let first = Day(1900, 1, 1)!, last = Day(2200, 12, 31)!
}
