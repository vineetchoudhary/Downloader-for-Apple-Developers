import AppKit
import IOKit.pwr_mgt
import SwiftUI

/// What happens once everything has been downloaded.
enum WhenDone: String, CaseIterable {
    case nothing, sleep, shutDown, runShortcut

    var title: LocalizedStringKey {
        switch self {
        case .nothing: "Do Nothing"
        case .sleep: "Sleep"
        case .shutDown: "Shut Down"
        case .runShortcut: "Run a Shortcut"
        }
    }
}

/// Puts the Mac to sleep, shuts it down, or runs a shortcut.
final class Finisher {
    private var countdown: Task<Void, Never>?
    private var panel: NSPanel?
    /// Keeps the Mac awake during the countdown. The downloads don't any more, and a Mac that falls asleep never gets
    /// to the end.
    private var wakefulness: (any NSObjectProtocol)?

    var isCountingDown: Bool { countdown != nil }

    /// Leaves someone who is there a minute to object.
    ///
    /// - Parameters:
    ///   - mayGoOn: Whether there is still nothing to do. A new download ends the countdown.
    ///   - didAnswer: Called when someone objects, and right before it happens.
    func countDown(to action: WhenDone, while mayGoOn: @escaping () -> Bool, didAnswer: @escaping () -> Void) {
        stop()
        wakefulness = Self.stayAwake("Counting down")
        let state = Countdown(action: action)
        state.cancel = { [weak self] in
            self?.stop()
            didAnswer()
        }
        state.hurry = { [weak state] in state?.seconds = 0 }
        show(state)
        countdown = Task { [weak self] in
            while state.seconds > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                guard mayGoOn() else {
                    self?.stop()
                    return
                }
                if state.seconds > 0 { state.seconds -= 1 }
            }
            self?.stop()
            didAnswer()
            action == .sleep ? Self.sleep() : Self.shutDown()
        }
    }

    /// Ends the countdown, if there is one.
    func stop() {
        countdown?.cancel()
        countdown = nil
        panel?.close()
        panel = nil
        if let wakefulness { ProcessInfo.processInfo.endActivity(wakefulness) }
        wakefulness = nil
    }

    private static func stayAwake(_ reason: String) -> any NSObjectProtocol {
        ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: reason)
    }

    /// In front of everything, but without taking the keyboard from someone who is typing.
    private func show(_ state: Countdown) {
        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.level = .modalPanel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.title = "All Downloads Are Done"
        panel.contentViewController = NSHostingController(rootView: CountdownView(state: state))
        panel.center()
        panel.orderFrontRegardless()
        self.panel = panel
    }

    private static func sleep() {
        let port = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
        guard port != 0 else { return }
        IOPMSleepSystem(port)
        IOServiceClose(port)
    }

    // MARK: Shutting down

    /// The part of macOS that can do it. Other apps may still object, for example because of a document.
    private static var loginWindow: NSAppleEventDescriptor { NSAppleEventDescriptor(bundleIdentifier: "com.apple.loginwindow") }

    private static func shutDown() {
        // All apps have to quit first, and some take their time. If one of them refuses to, the Mac may sleep again.
        let wakefulness = stayAwake("Shutting down")
        Task {
            try? await Task.sleep(for: .seconds(120))
            ProcessInfo.processInfo.endActivity(wakefulness)
        }
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEShutDown), targetDescriptor: loginWindow,
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
        )
        _ = try? event.sendEvent(options: .noReply, timeout: 10)
    }

    /// Whether macOS lets the app shut down the Mac. The first time, it asks whoever is there.
    static func askToShutDown() async -> Bool {
        await withCheckedContinuation { answer in
            DispatchQueue.global().async {
                let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.loginwindow")
                answer.resume(returning: AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, true) == noErr)
            }
        }
    }

    static func explainWhyNot() {
        let alert = NSAlert()
        alert.messageText = "macOS doesn't let the app shut down your Mac."
        alert.informativeText = "To allow it, open Privacy & Security in System Settings, choose Automation, and turn on “loginwindow” for this app."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
        }
    }

    // MARK: Shortcuts

    /// The names of all shortcuts on this Mac.
    static func shortcuts() async -> [String] {
        await run(["list"]).output.split(separator: "\n").map(String.init).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
    }

    /// - Returns: What went wrong, if anything.
    static func runShortcut(_ name: String) async -> String? {
        let wakefulness = stayAwake("Running a shortcut")
        defer { ProcessInfo.processInfo.endActivity(wakefulness) }
        let (output, isGood) = await run(["run", name])
        // Such as "Error: The operation couldn't be completed. Couldn't find shortcut".
        let reason = output.split(separator: /(Error: |\. )/).last.map(String.init)
        return isGood ? nil : reason.map { $0 + "." } ?? "Try it in the Shortcuts app."
    }

    private static func run(_ arguments: [String]) async -> (output: String, isGood: Bool) {
        await withCheckedContinuation { answer in
            DispatchQueue.global().async {
                let process = Process()
                process.executableURL = URL(filePath: "/usr/bin/shortcuts")
                process.arguments = arguments
                let pipe = Pipe()
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = pipe
                process.standardError = pipe
                do {
                    try process.run()
                    let output = try pipe.fileHandleForReading.readToEnd() ?? Data()
                    process.waitUntilExit()
                    let text = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    answer.resume(returning: (text, process.terminationStatus == 0))
                } catch {
                    answer.resume(returning: (error.localizedDescription, false))
                }
            }
        }
    }
}

@Observable
private final class Countdown {
    let action: WhenDone
    var seconds = 60
    @ObservationIgnored var cancel = {}
    @ObservationIgnored var hurry = {}

    init(action: WhenDone) { self.action = action }
}

private struct CountdownView: View {
    let state: Countdown

    var body: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("All downloads are done.").font(.headline)
                let time = state.seconds == 1 ? "1 second" : "\(state.seconds) seconds"
                Text("Your Mac \(state.action == .sleep ? "goes to sleep" : "shuts down") in \(time).")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            HStack {
                Button(state.action == .sleep ? "Sleep Now" : "Shut Down Now", action: state.hurry)
                Button("Cancel", action: state.cancel)
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
        .padding(28)
        .frame(width: 320)
    }
}

/// Chooses what happens when everything is done.
struct WhenDonePicker: View {
    let app: AppModel
    /// A menu has no room to choose a shortcut, so it offers the one from Settings, if there is one.
    var isInMenu = false

    var body: some View {
        Picker(
            isInMenu ? "When All Downloads Are Done" : "When all downloads are done",
            selection: Binding { app.preferences.whenDone } set: { app.setWhenDone($0) }
        ) {
            ForEach([WhenDone.nothing, .sleep, .shutDown], id: \.self) { Text($0.title).tag($0) }
            if !isInMenu {
                Text(WhenDone.runShortcut.title).tag(WhenDone.runShortcut)
            } else if !app.preferences.shortcut.isEmpty {
                Text("Run “\(app.preferences.shortcut)”").tag(WhenDone.runShortcut)
            }
        }
    }
}
