import AppKit

enum AppPrivacy {
    private static let privateApps: Set<String> = [
        "com.apple.Passwords", "com.apple.keychainaccess", "com.apple.loginwindow",
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable",
        "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
        "com.dashlane.Dashlane", "com.lastpass.LastPass", "org.keepassxc.keepassxc"
    ]

    static func excludes(_ id: String?, additional: Set<String>) -> Bool {
        guard let id, !id.isEmpty else { return true }
        return privateApps.contains(id) || additional.contains(id)
    }

    static func observable(role: String, subrole: String?) -> Bool {
        (role == kAXTextAreaRole || role == kAXTextFieldRole)
            && (subrole == "" || subrole == kAXSearchFieldSubrole)
    }
}
