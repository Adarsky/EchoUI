import Foundation

struct OpenRouterBalanceSnapshot: Sendable {
    let totalUsage: Double?
    let totalCredits: Double?
    let balance: Double?
}

enum OpenRouterBalanceServiceError: LocalizedError {
    case missingAPIKey
    case invalidURL(String)
    case insecureTransportRequired
    case insecureAPIKeyTransport
    case invalidResponse
    case invalidPayload
    case server(statusCode: Int, message: String?)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Missing OpenRouter API key."
        case .invalidURL:
            return "Invalid OpenRouter URL."
        case .insecureTransportRequired:
            return "Official OpenRouter endpoints must use HTTPS."
        case .insecureAPIKeyTransport:
            return "OpenRouter balance requires HTTPS because it uses an API key."
        case .invalidResponse:
            return "Invalid response from OpenRouter."
        case .invalidPayload:
            return "OpenRouter returned an unexpected payload."
        case let .server(statusCode, message):
            if let message, !message.isEmpty {
                return "OpenRouter error \(statusCode): \(message)"
            }
            return "OpenRouter error \(statusCode)."
        }
    }
}

enum OpenRouterBalanceService {
    static func fetchBalance(
        baseURL: String,
        apiKey: String,
        tlsPolicy: TLSPolicy = .strict
    ) async throws -> OpenRouterBalanceSnapshot {
        let normalizedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedKey.isEmpty else {
            throw OpenRouterBalanceServiceError.missingAPIKey
        }

        let endpoint = APIType.openrouter.endpoint(baseURL: baseURL, path: "credits")
        guard let url = URL(string: endpoint) else {
            throw OpenRouterBalanceServiceError.invalidURL(endpoint)
        }
        guard APIType.openrouter.isSecureTransportURL(url, baseURL: baseURL) else {
            throw OpenRouterBalanceServiceError.insecureTransportRequired
        }
        guard let bearerToken = APIAuthorization.bearerHeaderValue(apiKey: normalizedKey, for: url) else {
            throw OpenRouterBalanceServiceError.insecureAPIKeyTransport
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.addValue(bearerToken, forHTTPHeaderField: "Authorization")
        request.addValue("application/json", forHTTPHeaderField: "Accept")
        request.applyOpenRouterAttributionHeaders()

        let session = TLSSessionFactory.makeSession(policy: tlsPolicy)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await APIResponseReader.data(
            for: request, session: session, maximumByteCount: 256 * 1_024
        )
        guard let httpResponse = response as? HTTPURLResponse else {
            throw OpenRouterBalanceServiceError.invalidResponse
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            throw OpenRouterBalanceServiceError.server(
                statusCode: httpResponse.statusCode,
                message: OpenRouterHTTPError.message(statusCode: httpResponse.statusCode, data: data)
            )
        }

        return try decodeSnapshot(from: data)
    }

    static func decodeSnapshot(from data: Data) throws -> OpenRouterBalanceSnapshot {
        guard
            let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let payload = root["data"] as? [String: Any]
        else {
            throw OpenRouterBalanceServiceError.invalidPayload
        }

        let totalCredits = parseNumber(payload["total_credits"])
        let totalUsage = parseNumber(payload["total_usage"])
        let computedBalance: Double?
        if let totalCredits, let totalUsage {
            computedBalance = NSDecimalNumber(decimal: totalCredits - totalUsage).doubleValue
        } else {
            computedBalance = nil
        }

        return OpenRouterBalanceSnapshot(
            totalUsage: totalUsage.map { NSDecimalNumber(decimal: $0).doubleValue },
            totalCredits: totalCredits.map { NSDecimalNumber(decimal: $0).doubleValue },
            balance: computedBalance
        )
    }

    private static func parseNumber(_ value: Any?) -> Decimal? {
        let text: String
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            text = number.stringValue
        } else if let string = value as? String, Double(string)?.isFinite == true {
            text = string
        } else {
            return nil
        }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }
}
