import Foundation

enum APIStreamError: LocalizedError, Equatable {
    case incompleteStream
    case providerFailure(statusCode: Int?)
    case responseTooLarge
    case malformedEvent

    var errorDescription: String? {
        switch self {
        case .incompleteStream:
            "The reply stream ended before the server finished. Try again."
        case .providerFailure(let statusCode):
            switch statusCode {
            case 401, 403: "Authentication failed. Check your API key and permissions."
            case 429: "Rate limit reached. Please retry in a moment."
            case 408, 504: "The server timed out. Please try again."
            default: "The provider could not finish the reply. Try again."
            }
        case .responseTooLarge:
            "The server response exceeded the size limit. Request less data or review the server settings."
        case .malformedEvent:
            "The server sent an invalid reply stream. Check the server settings and try again."
        }
    }
}
