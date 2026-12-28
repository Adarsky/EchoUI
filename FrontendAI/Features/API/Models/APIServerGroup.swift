import Foundation
import Network

/// The protocol selects the wire format. Only an official host gets a provider logo.
struct APIEndpointIdentity: Equatable {
    enum Kind: Int, CaseIterable {
        case openAI, openRouter, selfHosted, other

        var title: String {
            switch self {
            case .openAI: "Official OpenAI"
            case .openRouter: "Official OpenRouter"
            case .selfHosted: "Self-hosted"
            case .other: "Other APIs"
            }
        }
    }

    let kind: Kind
    let address: String

    init(type: APIType, baseURL: String) {
        let normalized = type.normalizedBaseURL(baseURL)
        guard let components = type.urlComponents(from: normalized),
              let host = components.host?.lowercased(), !host.isEmpty else {
            kind = .other
            address = ""
            return
        }
        let literal = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if type.requiresHTTPSForOfficialEndpoint(baseURL: normalized) {
            kind = type == .openai ? .openAI : .openRouter
        } else if IPv4Address(literal) != nil || IPv6Address(literal) != nil ||
                    !host.contains(".") || [".local", ".lan", ".localhost", ".internal", ".home.arpa"].contains(where: host.hasSuffix) {
            kind = .selfHosted
        } else {
            kind = .other
        }
        // Keep tenant paths distinct while excluding credentials, query strings and fragments.
        let name = literal.contains(":") ? "[\(literal)]" : host
        let port = components.port.map { ":\($0)" } ?? ""
        let path = components.percentEncodedPath == "/" ? "" : components.percentEncodedPath
        address = name + port + path
    }
}

extension APIServer {
    var endpointIdentity: APIEndpointIdentity { .init(type: type, baseURL: baseURL) }
}

struct APIServerGroup: Identifiable {
    let id: APIEndpointIdentity.Kind
    var title: String { id.title }
    let servers: [APIServer]
}
