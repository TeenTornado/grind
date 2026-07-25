import Foundation

/// The GraphQL envelope every LeetCode response is wrapped in: `{ data, errors }`.
/// We decode into this first so a shape change fails loudly at the boundary
/// (§12) instead of silently producing empty UI.
public struct GraphQLResponse<T: Decodable & Sendable>: Decodable, Sendable {
    public let data: T?
    public let errors: [GraphQLError]?
}

/// A single GraphQL error entry. LeetCode returns these with a `message` and
/// optional source `locations`; message is all we surface.
public struct GraphQLError: Decodable, Sendable, Equatable {
    public let message: String
}
