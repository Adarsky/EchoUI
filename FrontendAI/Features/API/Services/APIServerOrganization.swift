import Foundation

enum APIServerOrganization {
    static func pinnedServers(from servers: [APIServer]) -> [APIServer] {
        manuallyOrdered(servers.filter(\.isPinned))
    }

    static func groups(from servers: [APIServer]) -> [APIServerGroup] {
        let grouped = Dictionary(grouping: servers.filter { !$0.isPinned }, by: \.endpointIdentity.kind)
        return APIEndpointIdentity.Kind.allCases.compactMap { kind in
            guard let members = grouped[kind] else { return nil }
            return APIServerGroup(id: kind, servers: manuallyOrdered(members))
        }
    }

    static func peers(of server: APIServer, in servers: [APIServer]) -> [APIServer] {
        let matchingServers = servers.filter { candidate in
            candidate.isPinned == server.isPinned
                && (server.isPinned || candidate.endpointIdentity.kind == server.endpointIdentity.kind)
        }
        return manuallyOrdered(matchingServers)
    }

    static func applyManualOrder(_ orderedServers: [APIServer]) {
        for (index, server) in orderedServers.enumerated() {
            server.sortOrder = index
        }
    }

    static func sorted(_ servers: [APIServer], by option: APIServerSortOption) -> [APIServer] {
        servers.sorted { lhs, rhs in
            let primaryComparison: ComparisonResult
            switch option {
            case .name:
                primaryComparison = lhs.name.localizedStandardCompare(rhs.name)
            case .model:
                primaryComparison = lhs.selectedModel.localizedStandardCompare(rhs.selectedModel)
            }

            if primaryComparison != .orderedSame {
                return primaryComparison == .orderedAscending
            }
            return stableComparison(lhs, rhs)
        }
    }

    static func suggestedCloneName(for server: APIServer, among servers: [APIServer]) -> String {
        let baseName = server.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let existingNames = Set(servers.map { $0.name.lowercased() })
        let firstCandidate = cloneName(baseName: baseName, suffix: " Copy")

        guard existingNames.contains(firstCandidate.lowercased()) else {
            return firstCandidate
        }

        var copyNumber = 2
        var candidate = cloneName(baseName: baseName, suffix: " Copy \(copyNumber)")
        while existingNames.contains(candidate.lowercased()) {
            copyNumber += 1
            candidate = cloneName(baseName: baseName, suffix: " Copy \(copyNumber)")
        }
        return candidate
    }

    private static func manuallyOrdered(_ servers: [APIServer]) -> [APIServer] {
        servers.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            return stableComparison(lhs, rhs)
        }
    }

    private static func stableComparison(_ lhs: APIServer, _ rhs: APIServer) -> Bool {
        let nameComparison = lhs.name.localizedStandardCompare(rhs.name)
        if nameComparison != .orderedSame {
            return nameComparison == .orderedAscending
        }
        return lhs.uuid.uuidString < rhs.uuid.uuidString
    }

    private static func cloneName(baseName: String, suffix: String) -> String {
        let availableCharacterCount = max(APIServer.maximumNameLength - suffix.count, 0)
        let shortenedBaseName = String(baseName.prefix(availableCharacterCount))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(shortenedBaseName)\(suffix)"
    }
}
