import Foundation

enum OpenRouterHTTPError {
    static func message(statusCode: Int, data: Data) -> String? {
        switch statusCode {
        case 401, 403: return "Authentication failed. Check your OpenRouter API key."
        case 404: return "OpenRouter endpoint was not found."
        case 408, 504: return "OpenRouter timed out. Please try again."
        case 429: return "OpenRouter rate limit reached. Please retry shortly."
        case 500...599: return "OpenRouter is currently unavailable."
        default: break
        }

        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let error = root["error"] as? [String: Any]
            if let raw = error?["message"] as? String ?? root["message"] as? String,
               let message = sanitizedMessage(raw) {
                return message
            }
        }
        return (400..<500).contains(statusCode) ? "OpenRouter rejected the request." : nil
    }

    private static func sanitizedMessage(_ raw: String) -> String? {
        let message = raw.replacing("\n", with: " ").replacing("\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let blocked = [
            "<script", "file://", "/users/", "/var/", "begin private key",
            "secret=", "token=", "authorization:", "bearer ", "sk-"
        ]
        let lowercased = message.lowercased()
        guard !message.isEmpty, !blocked.contains(where: lowercased.contains) else { return nil }
        return message.count > 140 ? String(message.prefix(140)) + "…" : message
    }
}
