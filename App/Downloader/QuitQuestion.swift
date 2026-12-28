import AppKit
import Downloads

/// Asks whether to quit while downloads are active.
struct QuitQuestion {
    private let title: String
    private let explanation: String
    private let losesSomething: Bool

    /// - Parameters:
    ///   - active: The downloads that are under way.
    ///   - startsAgain: Whether the app opens again by itself. Then only what would get lost matters.
    /// - Returns: Nil if there is nothing to ask.
    init?(about active: [Download], startsAgain: Bool) {
        let inBrowser = active.filter(\.isInBrowser)
        let unpacking = active.filter { $0.state == .unpacking }
        let comparing = active.filter { $0.state == .comparing }
        let others = active.count - inBrowser.count - unpacking.count - comparing.count
        losesSomething = others < active.count
        guard startsAgain ? losesSomething : !active.isEmpty else { return nil }

        title = if active.count > 1 { "Quit while \(active.count) downloads are active?" }
            else if !unpacking.isEmpty { "Quit while “\(active[0].name)” is being unpacked?" }
            else if !comparing.isEmpty { "Quit while “\(active[0].name)” is being checked?" }
            else { "Quit while “\(active[0].name)” is downloading?" }

        var sentences: [String] = []
        if !inBrowser.isEmpty {
            let them = inBrowser.count == 1 ? "it" : "them"
            sentences.append("\(names(of: inBrowser, among: active)) can't continue later, because only the app's browser can download \(them).")
        }
        if !unpacking.isEmpty {
            sentences.append("\(names(of: unpacking, among: active)) won't be unpacked, but the download is complete.")
        }
        if !comparing.isEmpty {
            sentences.append("\(names(of: comparing, among: active)) won't be checked, but the download is complete.")
        }
        if others > 0 {
            let they = losesSomething ? (others == 1 ? "The other one continues" : "The others continue")
                : (others == 1 ? "It continues" : "They continue")
            sentences.append("\(they) when you open the app again.")
        }
        explanation = sentences.joined(separator: " ")
    }

    func isAnsweredWithQuit() -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = explanation
        alert.addButton(withTitle: "Quit").hasDestructiveAction = losesSomething
        alert.addButton(withTitle: "Cancel")
        // Someone may have used the Dock while another app is in front.
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }
}

private func names(of downloads: [Download], among active: [Download]) -> String {
    if downloads.count > 3 { return downloads.count == active.count ? "They" : "\(downloads.count) of them" }
    return downloads.map { "“\($0.name)”" }.formatted(.list(type: .and))
}
