import Foundation
@testable import GrindKit

/// Anchors `Bundle(for:)` to the test bundle so we can load the recorded
/// GraphQL JSON fixtures copied in as resources (see `project.yml`).
final class FixtureBundleMarker {}

enum Fixture {
    enum Error: Swift.Error, CustomStringConvertible {
        case missing(String)
        var description: String {
            switch self {
            case let .missing(name): "Fixture '\(name).json' not found in the test bundle"
            }
        }
    }

    /// Raw bytes of `<name>.json` from the test bundle.
    static func data(_ name: String) throws -> Data {
        let bundle = Bundle(for: FixtureBundleMarker.self)
        guard let url = bundle.url(forResource: name, withExtension: "json") else {
            throw Error.missing(name)
        }
        return try Data(contentsOf: url)
    }

    /// Decode a fixture through the full `{ data, errors }` envelope, returning
    /// the payload — exactly the path `GraphQLClient` takes in production.
    static func decode<T: Decodable & Sendable>(_ name: String, as _: T.Type = T.self) throws -> T {
        let envelope = try JSONDecoder().decode(
            GraphQLResponse<T>.self, from: data(name)
        )
        if let errors = envelope.errors, !errors.isEmpty {
            throw GraphQLClientError.graphQLErrors(errors.map(\.message))
        }
        guard let payload = envelope.data else { throw GraphQLClientError.emptyData }
        return payload
    }
}
