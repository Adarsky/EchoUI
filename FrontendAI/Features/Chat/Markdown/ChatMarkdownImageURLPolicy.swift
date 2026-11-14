import Foundation

enum ChatMarkdownImageURLPolicy {
    /// Image downloads have a narrower policy than links opened deliberately in a browser.
    /// DNS names are not an allowlist: loading still requires a tap naming the destination.
    static func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil,
              url.port == nil || url.port == 443,
              var host = url.host?.lowercased() else { return false }
        if host.hasSuffix(".") { host.removeLast() }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2,
              labels.allSatisfy({ label in
                  !label.isEmpty && label.first != "-" && label.last != "-" &&
                  label.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
              }),
              labels.last?.utf8.contains(where: { (97...122).contains($0) }) == true else { return false }

        let localSuffixes = ["localhost", "local", "internal", "lan", "home", "home.arpa"]
        return !localSuffixes.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}
