import Foundation
import Security
import Testing
@testable import FrontendAI

@MainActor
struct APIEndpointBindingTests {
    @Test
    func restoredConfigurationCannotReuseAnotherEndpointsKey() throws {
        let server = makeServer()
        defer { server.deleteAPIKeyFromKeychain() }
        try server.setAPIKeyInKeychain("synthetic-value")
        let original = try #require(try server.storedCredential())

        let restored = makeServer(uuid: server.uuid)
        restored.baseURL = "https://EXAMPLE.invalid/Team/v1/"
        #expect(try restored.readAPIKeyFromKeychain() == "synthetic-value")
        restored.baseURL = "https://example.invalid/team"
        #expect(restored.apiKey == nil)
        #expect(try !restored.migrateAPIKeyToKeychain())
        #expect(restored.apiKey == nil)

        restored.baseURL = server.baseURL
        restored.type = .openrouter
        #expect(restored.apiKey == nil)
        restored.type = .openai
        restored.allowInsecureTLS = true
        restored.customCACertificateData = Data([1, 2, 3])
        #expect(restored.apiKey == nil)

        try restored.setAPIKeyInKeychain("replacement-value")
        #expect(server.apiKey == nil)
        #expect(restored.apiKey == "replacement-value")
        try restored.restoreCredential(original)
        #expect(server.apiKey == "synthetic-value")
        #expect(restored.apiKey == nil)
    }

    @Test(arguments: [false, true])
    func legacyKeychainBindingRequiresOriginalStore(restored: Bool) throws {
        let suite = "APIEndpointBindingTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let server = makeServer()
        defer {
            server.deleteAPIKeyFromKeychain()
            defaults.removePersistentDomain(forName: suite)
        }

        // Match the exact UUID-only format used by pre-binding installations.
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "com.frontendai.app") + ".api-keys",
            kSecAttrAccount as String: server.uuid.uuidString,
            kSecValueData as String: Data("legacy-test-value".utf8)
        ]
        let status = SecItemAdd(item as CFDictionary, nil)
        try #require(status == errSecSuccess)
        if restored { APIServer.disableUnboundKeychainMigration(defaults: defaults) }

        let migrated = try server.migrateAPIKeyToKeychain(defaults: defaults)
        #expect(migrated == !restored)
        #expect(server.apiKey == (restored ? nil : "legacy-test-value"))
        #expect(try server.storedCredential() != nil)
        #expect(try !server.migrateAPIKeyToKeychain(defaults: defaults))
    }

    @Test
    func catalogRequestDetectsServerAndCredentialChanges() {
        let original = APIModelCatalogRequest(type: .openai, baseURL: "https://example.invalid/Team",
                                              apiKey: "one", tlsPolicy: .strict)
        let changedKey = APIModelCatalogRequest(type: .openai, baseURL: original.baseURL,
                                                apiKey: "two", tlsPolicy: .strict)
        let changedPath = APIModelCatalogRequest(type: .openai, baseURL: "https://example.invalid/team",
                                                 apiKey: "one", tlsPolicy: .strict)
        #expect(original != changedKey)
        #expect(original.hasSameEndpoint(as: changedKey))
        #expect(!original.hasSameEndpoint(as: changedPath))
    }

    private func makeServer(uuid: UUID = UUID()) -> APIServer {
        APIServer(uuid: uuid, name: "Test", baseURL: "https://example.invalid/Team",
                  selectedModel: "test", type: .openai)
    }
}
