import Foundation

/// A missing list means the endpoint has no discovery API. An empty list means
/// it reported no adjustable levels. Default always omits the request parameter.
struct ModelCapabilities: Codable, Equatable, Sendable {
    let levels: [String]?
    let contextLength: Int?
    let defaultEffort: String?
    var inputModalities: [String]?

    init(levels: [String]? = nil, contextLength: Int? = nil, defaultEffort: String? = nil,
         inputModalities: [String]? = nil) {
        self.levels = levels
        self.contextLength = contextLength.flatMap { $0 > 0 ? $0 : nil }
        self.defaultEffort = defaultEffort
        self.inputModalities = inputModalities
    }

    var efforts: [APIThinkingEffort] {
        guard let levels else { return APIThinkingEffort.allCases }
        // OpenRouter orders levels high to low, llama.cpp orders them low to high.
        return APIThinkingEffort.allCases.filter { $0 == .automatic || levels.contains($0.rawValue) }
    }

    func resolved(_ requested: APIThinkingEffort) -> APIThinkingEffort {
        efforts.contains(requested) ? requested : .automatic
    }
}

extension OpenRouterModel {
    struct Reasoning: Codable, Equatable, Sendable {
        let supportedEfforts: [String]
        let defaultEffort: String?
        let mandatory: Bool

        enum CodingKeys: String, CodingKey {
            case supportedEfforts = "supported_efforts"
            case defaultEffort = "default_effort"
            case mandatory
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            mandatory = (try? values.decode(Bool.self, forKey: .mandatory)) ?? false
            defaultEffort = try? values.decode(String.self, forKey: .defaultEffort)
            // An explicit null advertises every gateway level. An absent key
            // advertises no effort selector, including on toggle-only models.
            if values.contains(.supportedEfforts), try values.decodeNil(forKey: .supportedEfforts) {
                supportedEfforts = APIThinkingEffort.allCases.compactMap(\.reasoningEffortValue)
            } else {
                supportedEfforts = (try? values.decode([String].self, forKey: .supportedEfforts)) ?? []
            }
        }
    }

    func capabilities(official: Bool) -> ModelCapabilities {
        var levels = reasoning?.supportedEfforts
        if reasoning?.mandatory == true { levels?.removeAll { $0 == "none" } }
        if official && levels == nil { levels = [] }
        return ModelCapabilities(levels: levels, contextLength: contextLength, defaultEffort: reasoning?.defaultEffort,
                                 inputModalities: inputTypes)
    }

    var inputTypes: [String]? {
        if let types = architecture?.inputModalities { return types }
        guard let modality = architecture?.modality, let arrow = modality.range(of: "->") else { return nil }
        return modality[..<arrow.lowerBound].split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
