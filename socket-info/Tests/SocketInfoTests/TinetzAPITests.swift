import Foundation
import Testing
@testable import SocketInfo

private let login = TinetzLogin(email: "Example@example.invalid", password: "test-only:pässword",
                                link: MeterLink("https://netzkundenportal.tinetz.at/meters/\(UUID())?contractId=\(UUID())")!,
                                seriesID: "1")

@Test func cognitoProofMatchesReference() throws {
    // Independent test vector from amazon-cognito-identity-js 6.3.15 with fixed inputs.
    let srp = TinetzSRP(random: Data(repeating: 0xfa, count: 32))
    let proof = try srp.proof(["USER_ID_FOR_SRP": "test-user", "SECRET_BLOCK": "YmxvY2s=",
                               "SRP_B": String(repeating: "ee", count: 384), "SALT": String(repeating: "85", count: 16)],
                              pool: "ExamplePool", password: "päss:word", now: Date(timeIntervalSince1970: 0))
    #expect(proof["TIMESTAMP"] == "Thu Jan 1 00:00:00 UTC 1970")
    #expect(proof["PASSWORD_CLAIM_SIGNATURE"] == "pmGUzyX7jxbQTfTOM90ADFYBiXlOjMMQGQBSUhE2uQo=")
    #expect(throws: DiagnosticError.self) {
        try srp.proof(["USER_ID_FOR_SRP": "u", "SRP_B": "00", "SECRET_BLOCK": "Yg==", "SALT": "ff"],
                      pool: "p", password: "pw")
    }
}

private actor Service {
    var attempts = 0
    var reads = 0
    var failures: [Int]
    let reject: Bool

    init(_ failures: [Int], reject: Bool = false) {
        self.failures = failures
        self.reject = reject
    }

    func respond(_ request: URLRequest) throws -> (Data, Int) {
        let url = try #require(request.url)
        #expect(url.scheme == "https")
        #expect(!url.absoluteString.contains(login.email))
        if let body = request.httpBody {
            #expect(url.host == "cognito-idp.eu-central-1.amazonaws.com")
            #expect(!String(decoding: body, as: UTF8.self).contains(login.password))
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            if json["AuthFlow"] as? String == "USER_SRP_AUTH" {
                attempts += 1
                let params = try #require(json["AuthParameters"] as? [String: String])
                #expect(params["USERNAME"] == login.email.lowercased())
                return (Data(#"{"ChallengeName":"PASSWORD_VERIFIER","Session":"test","ChallengeParameters":{"USER_ID_FOR_SRP":"uid","SRP_B":"1234","SALT":"ff","SECRET_BLOCK":"Yg=="}}"#.utf8), 200)
            }
            #expect(json["Session"] as? String == "test")
            if reject { return (Data(#"{"__type":"NotAuthorizedException"}"#.utf8), 400) }
            return (Data("{\"AuthenticationResult\":{\"IdToken\":\"id-\(attempts)\",\"ExpiresIn\":3600}}".utf8), 200)
        }
        #expect(url.host == "customer-portal-api.sls.epilot.io")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer id-\(attempts)")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.contains(.init(name: "context_entities[1][entity_id]", value: login.link.contract.uuidString.lowercased())))
        if url.path.hasSuffix("/metadata") {
            return (Data(#"{"type_options":[{"id":1,"unit":"kWh","label":{"de":"Bezug"}}],"intervals":["PT15M"]}"#.utf8), 200)
        }
        #expect(items.contains(.init(name: "interval", value: "P1D")))
        #expect(items.contains(.init(name: "meter_id", value: login.link.meter.uuidString.lowercased())))
        reads += 1
        if !failures.isEmpty { return (Data(), failures.removeFirst()) }
        return (Data(#"{"consumptions":[{"timestamp":"2025-01-02T00:00:00Z","type":1,"value":"12.345"}]}"#.utf8), 200)
    }
}

private let period = HomeRange.month.interval(at: Date(timeIntervalSince1970: 1_735_862_400))

@Test func automaticRenewalContinuesWithSameMeter() async throws {
    let mock = Service([401])
    let api = TinetzAPI { try await mock.respond($0) }
    let metadata = try await api.metadata(login)
    let series = try await api.read(login, metadata: metadata, window: period)
    #expect(series.first?.values.values.first == 12345)
    #expect(series.first?.title == "Bezug · kWh")
    #expect(await mock.attempts == 2)
    #expect(await mock.reads == 2)
}

@Test func accessDeniedStopsAfterOneRetry() async throws {
    let mock = Service([403, 403])
    let api = TinetzAPI { try await mock.respond($0) }
    let metadata = try await api.metadata(login)
    await #expect(throws: DiagnosticError.self) { try await api.read(login, metadata: metadata, window: period) }
    #expect(await mock.attempts == 2)
    #expect(await mock.reads == 2)
}

@Test func rejectedPasswordStopsWithoutRetry() async {
    let mock = Service([], reject: true)
    let api = TinetzAPI { try await mock.respond($0) }
    await #expect(throws: TinetzAuthError.rejected) { try await api.metadata(login) }
    #expect(await mock.attempts == 1)
    #expect(await mock.reads == 0)
}
