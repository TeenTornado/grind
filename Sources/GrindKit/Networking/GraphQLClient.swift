import Foundation

/// Abstraction over the network so tests inject recorded fixtures and never
/// touch the wire (§12: "zero network in tests").
public protocol GraphQLTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, URLResponse)
}

extension URLSession: GraphQLTransport {
    public func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await data(for: request)
    }
}

public enum GraphQLClientError: Error, Sendable, Equatable {
    case notHTTP
    case httpStatus(Int)
    case graphQLErrors([String])
    case emptyData
}

/// Well-known LeetCode endpoints. Built via `preconditionFailure` rather than a
/// force-unwrap so we honour §12 ("no force unwraps outside tests") while still
/// treating a malformed compile-time constant as a programmer error.
public enum LeetCode {
    public static let graphQLEndpoint: URL = {
        guard let url = URL(string: "https://leetcode.com/graphql/") else {
            preconditionFailure("LeetCode GraphQL endpoint constant is malformed")
        }
        return url
    }()

    public static let userAgent = "Grind/1.0 (macOS; +local)"
}

/// Minimal, testable GraphQL client for LeetCode. Sends one operation per
/// request, sets the headers LeetCode requires, optionally attaches the
/// Keychain session cookie, and decodes the `{ data, errors }` envelope —
/// throwing on GraphQL-level errors so breakage surfaces immediately.
public struct GraphQLClient: Sendable {
    private let endpoint: URL
    private let userAgent: String
    private let transport: any GraphQLTransport
    /// Supplies the optional `LEETCODE_SESSION` cookie. Defaults to none so the
    /// app works fully signed-out (§4). Keychain wiring lands at M7.
    private let cookieProvider: @Sendable () async -> String?

    public init(
        endpoint: URL = LeetCode.graphQLEndpoint,
        userAgent: String = LeetCode.userAgent,
        transport: any GraphQLTransport = URLSession.shared,
        cookieProvider: @escaping @Sendable () async -> String? = { nil }
    ) {
        self.endpoint = endpoint
        self.userAgent = userAgent
        self.transport = transport
        self.cookieProvider = cookieProvider
    }

    private struct RequestBody: Encodable {
        let query: String
        let operationName: String?
        let variables: AnyEncodable?
    }

    /// Execute one GraphQL operation and decode its `data` payload as `T`.
    public func execute<T: Decodable & Sendable>(
        query: String,
        operationName: String? = nil,
        variables: (any Encodable)? = nil,
        as _: T.Type = T.self
    ) async throws -> T {
        // Encode the body synchronously, before any suspension point, so no
        // non-Sendable `variables` value crosses an await.
        let body = RequestBody(
            query: query,
            operationName: operationName,
            variables: variables.map { AnyEncodable($0) }
        )
        let httpBody = try JSONEncoder().encode(body)

        let cookie = await cookieProvider()

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = httpBody
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://leetcode.com", forHTTPHeaderField: "Referer")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let cookie {
            request.setValue("LEETCODE_SESSION=\(cookie)", forHTTPHeaderField: "Cookie")
        }

        let (data, response) = try await transport.send(request)

        guard let http = response as? HTTPURLResponse else {
            throw GraphQLClientError.notHTTP
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw GraphQLClientError.httpStatus(http.statusCode)
        }

        let envelope = try JSONDecoder().decode(GraphQLResponse<T>.self, from: data)
        if let errors = envelope.errors, !errors.isEmpty {
            throw GraphQLClientError.graphQLErrors(errors.map(\.message))
        }
        guard let payload = envelope.data else {
            throw GraphQLClientError.emptyData
        }
        return payload
    }
}

/// Type-erasing wrapper so heterogeneous operation variables encode through a
/// single `RequestBody` type.
struct AnyEncodable: Encodable {
    private let encodeTo: (Encoder) throws -> Void
    init(_ wrapped: some Encodable) { encodeTo = wrapped.encode }
    func encode(to encoder: Encoder) throws { try encodeTo(encoder) }
}
