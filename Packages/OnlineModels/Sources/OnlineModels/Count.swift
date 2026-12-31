/// A number that came from a service or from a file, so it can be anything. Here it gets its limits, once, and whoever adds
/// some of them up can't run over.
@propertyWrapper public struct Count: Codable, Hashable, Sendable {
    /// More than all books together.
    public static let most = 1_000_000_000_000
    public static func limited(_ number: Int) -> Int { min(max(number, 0), most) }

    private var number: Int
    public var wrappedValue: Int { get { number } set { number = Self.limited(newValue) } }
    public init(wrappedValue: Int) { number = Self.limited(wrappedValue) }
    public init(from decoder: any Decoder) throws { self.init(wrappedValue: try decoder.singleValueContainer().decode(Int.self)) }
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(number)
    }
}
