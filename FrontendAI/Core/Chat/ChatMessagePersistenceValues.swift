import Foundation

struct ChatMessagePersistenceValues: Sendable {
    static let currentFormatVersion = 2

    let text: String
    let variants: [String]?
    let currentVariantIndex: Int?
    let messageFormatVersion: Int
    let variantFailureData: Data?

    init(variants storedVariants: [ChatStoredVariant], selectedIndex: Int, includeVariants: Bool) {
        text = storedVariants[selectedIndex].content
        variants = includeVariants && storedVariants.count > 1 ? storedVariants.map(\.content) : nil
        currentVariantIndex = includeVariants && storedVariants.count > 1 ? selectedIndex : nil
        messageFormatVersion = Self.currentFormatVersion
        let failures = includeVariants ? storedVariants.map(\.failure) : [storedVariants[selectedIndex].failure]
        variantFailureData = failures.contains(where: { $0 != nil })
            ? try? JSONEncoder().encode(failures)
            : nil
    }
}
