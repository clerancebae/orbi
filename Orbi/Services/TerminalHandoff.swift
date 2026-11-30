import AppKit

/// Hands text to you to send from the agent's terminal: copies it and brings that app forward.
/// Used where the agent must see a message you typed yourself (a push, a delete), since Claude
/// Code marks text a hook delivers as not coming from you. Orbi can't type into the terminal
/// itself without Accessibility access, so you paste (⌘V) and press Return.
@MainActor
enum TerminalHandoff {
    static func send(_ text: String, app bundleID: String?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        if let bundleID { AgentApps.activate(bundleID) }
    }
}
