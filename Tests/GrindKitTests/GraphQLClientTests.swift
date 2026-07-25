import Foundation
import Testing
@testable import GrindKit

/// Exercises `GraphQLClient` end-to-end with a stub transport — proving request
/// construction, header injection, cookie handling, and envelope/error decoding
/// without a single network call.
struct GraphQLClientTests {

    /// Records the request it was handed and replays canned bytes/response.
    final class StubTransport: GraphQLTransport, @unchecked Sendable {
        let data: Data
        let status: Int
        private(set) var captured: URLRequest?

        init(data: Data, status: Int = 200) {
            self.data = data
            self.status = status
        }

        func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
            captured = request
            let response = HTTPURLResponse(
                url: request.url!, statusCode: status,
                httpVersion: nil, headerFields: nil
            )!
            return (data, response)
        }
    }

    @Test func setsRequiredHeadersAndBody() async throws {
        let stub = StubTransport(data: try Fixture.data("dailyQuestion"))
        let client = GraphQLClient(transport: stub)

        _ = try await client.dailyQuestion()

        let req = try #require(stub.captured)
        #expect(req.httpMethod == "POST")
        #expect(req.url == LeetCode.graphQLEndpoint)
        #expect(req.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(req.value(forHTTPHeaderField: "Referer") == "https://leetcode.com")
        #expect(req.value(forHTTPHeaderField: "User-Agent") == LeetCode.userAgent)
        // No cookie by default — the app must work signed-out.
        #expect(req.value(forHTTPHeaderField: "Cookie") == nil)

        let body = try #require(req.httpBody)
        let json = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        #expect(json?["operationName"] as? String == "dailyQuestion")
        #expect((json?["query"] as? String)?.contains("activeDailyCodingChallengeQuestion") == true)
    }

    @Test func attachesSessionCookieWhenProvided() async throws {
        let stub = StubTransport(data: try Fixture.data("userProfile"))
        let client = GraphQLClient(transport: stub, cookieProvider: { "secret-token" })

        _ = try await client.userProfile(username: "Sreeram_Kumar")

        let cookie = try #require(stub.captured?.value(forHTTPHeaderField: "Cookie"))
        #expect(cookie == "LEETCODE_SESSION=secret-token")
    }

    @Test func encodesVariables() async throws {
        let stub = StubTransport(data: try Fixture.data("userProfile"))
        let client = GraphQLClient(transport: stub)

        _ = try await client.userProfile(username: "Sreeram_Kumar")

        let body = try #require(stub.captured?.httpBody)
        let json = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        let vars = json?["variables"] as? [String: Any]
        #expect(vars?["username"] as? String == "Sreeram_Kumar")
    }

    @Test func decodesTypedResult() async throws {
        let stub = StubTransport(data: try Fixture.data("userProfile"))
        let client = GraphQLClient(transport: stub)

        let profile = try await client.userProfile(username: "Sreeram_Kumar")
        #expect(profile.matchedUser?.username == "Sreeram_Kumar")
    }

    @Test func throwsOnHTTPError() async throws {
        let stub = StubTransport(data: Data("{}".utf8), status: 500)
        let client = GraphQLClient(transport: stub)

        await #expect(throws: GraphQLClientError.httpStatus(500)) {
            _ = try await client.dailyQuestion()
        }
    }

    @Test func throwsOnGraphQLErrors() async throws {
        // The exact `paidOnly` mistake from the spec, as LeetCode reports it.
        let payload = #"{"errors":[{"message":"Cannot query field \"paidOnly\""}]}"#
        let stub = StubTransport(data: Data(payload.utf8))
        let client = GraphQLClient(transport: stub)

        await #expect(throws: GraphQLClientError.self) {
            _ = try await client.dailyQuestion()
        }
    }
}
