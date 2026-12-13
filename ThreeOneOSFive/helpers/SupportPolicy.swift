import Foundation

enum ExploitSupportPolicy {
    /// hotd0g upstream covers iOS 15.0 through 27.3 (RC). This app uses
    /// NavigationStack, so its own deployment floor is iOS 16.0.
    static let upstreamHotd0gRange = "15.0–27.3 (RC)"
    static let verifiedHotd0gRange = "16.0–27.3 (RC)"

    static func supportsHotd0g(major: Int, minor: Int, patch: Int) -> Bool {
        guard minor >= 0, patch >= 0, major >= 16 else { return false }
        if major < 27 { return true }
        if major == 27 {
            return minor < 3 || (minor == 3 && patch == 0)
        }
        return false
    }

    static func isSupported(major: Int, minor: Int, patch: Int, build: String) -> Bool {
        supportsHotd0g(major: major, minor: minor, patch: patch)
    }
}
