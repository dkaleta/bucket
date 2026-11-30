import Foundation
import os

struct OpenAIClient {
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 18
        configuration.timeoutIntervalForResource = 20
        configuration.httpShouldSetCookies = false

        // The Service callback waits synchronously, so URLSession must complete off the main thread.
        let completionQueue = OperationQueue()
        completionQueue.name = "Custom Rewrite HTTP completion"
        completionQueue.maxConcurrentOperationCount = 1
        session = URLSession(configuration: configuration, delegate: RejectRedirects(), delegateQueue: completionQueue)
    }

    func rewrite(_ input: String, instructions: String, model: String, apiKey: String) throws -> String {
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(RewriteRequest(
            model: model,
            instructions: instructions + "\n\nReturn only the replacement text.",
            input: input,
            reasoning: model == RewritePreferences.defaultModel ? .init(effort: "none") : nil
        ))

        let completion = DispatchSemaphore(value: 0)
        let result = OSAllocatedUnfairLock<Result<String, Error>?>(initialState: nil)
        let task = session.dataTask(with: request) { data, response, error in
            let rewrite = Result { try Self.decode(data: data, response: response, error: error) }
            result.withLock { $0 = rewrite }
            completion.signal()
        }

        // Keep the callback's deadline below the 30-second NSTimeout declared in Info.plist.
        let deadline = DispatchTime.now() + .seconds(22)
        task.resume()
        guard completion.wait(timeout: deadline) == .success else {
            task.cancel()
            throw RequestError.timeout
        }
        guard let rewrite = result.withLock({ $0 }) else {
            throw RequestError.invalidResponse
        }
        return try rewrite.get()
    }

    private static func decode(data: Data?, response: URLResponse?, error: Error?) throws -> String {
        if let error {
            if (error as? URLError)?.code == .timedOut {
                throw RequestError.timeout
            }
            throw RequestError.connection
        }
        guard let response = response as? HTTPURLResponse, let data else {
            throw RequestError.invalidResponse
        }
        guard (200..<300).contains(response.statusCode) else {
            throw RequestError.http(response.statusCode)
        }
        guard let payload = try? JSONDecoder().decode(RewriteResponse.self, from: data) else {
            throw RequestError.invalidResponse
        }
        guard payload.status == "completed" else {
            throw RequestError.incomplete
        }

        let content = payload.output.filter { $0.type == "message" }.flatMap { $0.content ?? [] }
        let text = content.filter { $0.type == "output_text" }.compactMap(\.text).joined()
        guard !content.contains(where: { $0.type == "refusal" }),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw RequestError.noText
        }
        return text
    }

    private struct RewriteRequest: Encodable {
        struct Reasoning: Encodable {
            let effort: String
        }

        let model: String
        let instructions: String
        let input: String
        let reasoning: Reasoning?
        let store = false
    }

    private struct RewriteResponse: Decodable {
        struct Item: Decodable {
            struct Content: Decodable {
                let type: String
                let text: String?
            }

            let type: String
            let content: [Content]?
        }

        let status: String
        let output: [Item]
    }

    private enum RequestError: LocalizedError {
        case timeout, connection, invalidResponse, incomplete, noText
        case http(Int)

        var errorDescription: String? {
            switch self {
            case .timeout:
                "OpenAI took too long to respond. Try a shorter selection or a faster model."
            case .connection:
                "Custom Rewrite couldn’t connect to OpenAI. Check your internet connection and try again."
            case .invalidResponse:
                "OpenAI returned a response Custom Rewrite couldn’t read."
            case .incomplete:
                "OpenAI didn’t finish the rewrite."
            case .noText:
                "OpenAI didn’t return usable replacement text."
            case .http(401):
                "OpenAI rejected the API key. Check it in Custom Rewrite → Settings."
            case .http(403):
                "OpenAI denied access. Check that your API key can use the configured model."
            case .http(400), .http(404):
                "OpenAI rejected the request. Check the model ID in Custom Rewrite → Settings."
            case .http(429):
                "OpenAI declined the request due to rate limits or API quota."
            case .http(let status):
                "OpenAI returned HTTP \(status). Try again later."
            }
        }
    }
}

private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
