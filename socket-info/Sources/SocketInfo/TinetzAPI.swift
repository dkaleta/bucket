import Foundation

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
}

enum TinetzAuthError: Error { case rejected, challenge }

/// Each device signs in independently. Neither cookies nor tokens are persisted.
actor TinetzAPI {
    typealias Send = @Sendable (URLRequest) async throws -> (Data, Int)
    private let send: Send
    private var authorization: (revision: UUID, id: String, expires: Date)?
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 25
        return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }()

    init(send: @escaping Send = { request in
        let (data, response) = try await TinetzAPI.session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }) { self.send = send }

    // Public application IDs from TINETZ's epilot portal config and consumptionDataRetrieval extension.
    private static let client = "5hkipd74tand43nmutq86ks097"
    private static let pool = "uhQZA12im"

    private struct AuthResponse: Decodable {
        struct Tokens: Decodable {
            let IdToken: String
            let ExpiresIn: Int
        }
        let ChallengeName: String?
        let ChallengeParameters: [String: String]?
        let Session: String?
        let AuthenticationResult: Tokens?
    }

    private func cognito(_ operation: String, _ body: [String: Any]) async throws -> AuthResponse {
        try Task.checkCancellation()
        var request = URLRequest(url: URL(string: "https://cognito-idp.eu-central-1.amazonaws.com/")!)
        request.httpMethod = "POST"
        request.setValue("application/x-amz-json-1.1", forHTTPHeaderField: "Content-Type")
        request.setValue("AWSCognitoIdentityProviderService." + operation, forHTTPHeaderField: "X-Amz-Target")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, status) = try await send(request)
        try Task.checkCancellation()
        guard status == 200 else {
            let type = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["__type"] as? String ?? ""
            switch type.split(separator: "#").last {
            case "NotAuthorizedException", "UserNotFoundException": throw TinetzAuthError.rejected
            case "PasswordResetRequiredException", "UserNotConfirmedException": throw TinetzAuthError.challenge
            case "TooManyRequestsException", "LimitExceededException":
                throw DiagnosticError("TINETZ has temporarily limited sign-ins. Try again later.")
            default: throw DiagnosticError("TINETZ couldn’t complete sign-in (\(status)). Try again later.")
            }
        }
        return try JSONDecoder().decode(AuthResponse.self, from: data)
    }

    private func authenticate(_ login: TinetzLogin) async throws -> String {
        let srp = TinetzSRP()
        let start = try await cognito("InitiateAuth", [
            "AuthFlow": "USER_SRP_AUTH", "ClientId": Self.client,
            "AuthParameters": ["USERNAME": login.email.lowercased(), "SRP_A": srp.publicHex]
        ])
        guard start.ChallengeName == "PASSWORD_VERIFIER", let params = start.ChallengeParameters else {
            throw TinetzAuthError.challenge
        }
        var body: [String: Any] = ["ChallengeName": "PASSWORD_VERIFIER", "ClientId": Self.client,
                                   "ChallengeResponses": try srp.proof(params, pool: Self.pool, password: login.password)]
        body["Session"] = start.Session
        let result = try await cognito("RespondToAuthChallenge", body)
        guard let tokens = result.AuthenticationResult, !tokens.IdToken.isEmpty else { throw TinetzAuthError.challenge }
        authorization = (login.revision, tokens.IdToken, Date.now.addingTimeInterval(Double(tokens.ExpiresIn) - 60))
        return tokens.IdToken
    }

    private func get(_ login: TinetzLogin, path: String, query: [URLQueryItem] = []) async throws -> Data {
        var url = URLComponents(string: "https://customer-portal-api.sls.epilot.io/v2/portal/" + path)!
        var items = [URLQueryItem(name: "app_id", value: "b198cb68-120c-49de-956e-358d65747cab"),
                     URLQueryItem(name: "extensionId", value: "cfd07945-e08b-4166-98ff-0f00f72cff23")]
        for (index, entity) in [("meter", login.link.meter), ("contract", login.link.contract)].enumerated() {
            items.append(.init(name: "context_entities[\(index)][entity_id]", value: entity.1.uuidString.lowercased()))
            items.append(.init(name: "context_entities[\(index)][entity_schema]", value: entity.0))
        }
        url.queryItems = items + query
        var request = URLRequest(url: url.url!)
        request.setValue("Europe/Vienna", forHTTPHeaderField: "x-time-zone")
        request.setValue("de", forHTTPHeaderField: "Accept-Language")
        request.setValue(MeterLink.origin, forHTTPHeaderField: "Origin")
        for attempt in 0...1 {
            try Task.checkCancellation()
            let token: String
            if let authorization, authorization.revision == login.revision, authorization.expires > .now {
                token = authorization.id
            } else {
                token = try await authenticate(login)
            }
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            let (data, status) = try await send(request)
            try Task.checkCancellation()
            if status == 200 { return data }
            if status == 401 || status == 403 {
                authorization = nil
                if attempt == 0 { continue }
                throw DiagnosticError("TINETZ denied access. Check that the signed-in account has access to this meter.")
            }
            throw DiagnosticError("TINETZ couldn’t supply the readings (\(status)).")
        }
        throw CancellationError()
    }

    struct Metadata {
        let options: [PortalBatch.Option]
        let intervals: [String]
    }

    private func string(_ value: Any?) -> String? {
        if let n = value as? NSNumber { return n.stringValue }
        return value as? String
    }

    func metadata(_ login: TinetzLogin) async throws -> Metadata {
        let data = try await get(login, path: "visualization/metadata")
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DiagnosticError("Unrecognized meter configuration.")
        }
        let options = (json["type_options"] as? [[String: Any]] ?? []).compactMap { item -> PortalBatch.Option? in
            guard let id = string(item["id"]) else { return nil }
            let name = [item["label"], item["name"]].compactMap { ($0 as? [String: String])?["de"] ?? string($0) }.first
            return .init(id: id, unit: string(item["unit"]), method: string(item["statistical_method"]), name: name)
        }
        return Metadata(options: options, intervals: json["intervals"] as? [String] ?? [])
    }

    func read(_ login: TinetzLogin, metadata: Metadata, window: DateInterval, step: Int? = nil) async throws -> [PortalBatch.Series] {
        let format = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        let data = try await get(login, path: "consumption", query: [
            .init(name: "hookId", value: "consumption"),
            .init(name: "meter_id", value: login.link.meter.uuidString.lowercased()),
            .init(name: "from", value: format.format(window.start)),
            .init(name: "to", value: format.format(window.end.addingTimeInterval(-0.001))),
            .init(name: "interval", value: step == 900 ? "PT15M" : step == 3600 ? "PT1H" : "P1D")
        ])
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let values = json?["consumptions"] as? [[String: Any]] else {
            throw DiagnosticError("TINETZ returned an unfamiliar meter response.")
        }
        let readings = try values.map { item -> PortalBatch.Reading in
            guard let stamp = string(item["timestamp"]) else { throw DiagnosticError("Missing meter timestamp.") }
            return .init(timestamp: stamp, value: string(item["value"]).flatMap(Double.init),
                         type: string(item["type"]) ?? "", unit: string(item["unit"]))
        }
        return try PortalBatch(readings: readings, options: metadata.options).series(in: window, step: step)
    }
}
