import AppKit
import ApplicationServices
import FleetWidgetCore
import os

/// Brings forward the terminal window a session is running in.
///
/// The app is found by walking up from the session's terminal process to the
/// first ancestor that is a regular app (`claude` ← shell ← Cursor's terminal
/// host ← Cursor). The window inside it is then reached by the first strategy
/// that applies:
///
/// 1. A VS Code–family editor: reopen the open folder that contains the
///    session's directory. The editor focuses the window that already has it,
///    even full screen on another Space. No permission needed.
/// 2. Anything else: raise the window whose title names the session's folder,
///    via Accessibility. Only sees windows on the current Space.
/// 3. Otherwise, just bring the app forward.
///
/// This reaches the window, not the tab: an editor's integrated terminal offers
/// no outside control for selecting one of its terminals.
///
/// Each step is logged; follow along with
/// `log stream --predicate 'subsystem == "com.nicolasrojas.fleetwidget"'`.
enum TerminalFocuser {
    private static let log = Logger(subsystem: "com.nicolasrojas.fleetwidget", category: "focus")
    private static var hasPrompted = false

    /// Returns false when the session has no terminal or its app was not found.
    @discardableResult
    static func focus(_ session: LiveSession) -> Bool {
        log.notice("click on \(session.label, privacy: .public) terminalPid=\(session.terminalPid.map(String.init) ?? "nil", privacy: .public)")
        guard let pid = session.terminalPid else {
            log.notice("no terminal for this session")
            return false
        }
        guard let app = hostingApp(of: pid) else {
            log.error("no hosting app found above pid \(pid)")
            return false
        }
        log.notice("hosting app \(app.localizedName ?? "?", privacy: .public) pid=\(app.processIdentifier)")

        if focusEditorWindow(of: app, cwd: session.cwd) { return true }

        // Since macOS 14, `NSRunningApplication.activate` from an app that is not
        // itself active is routinely ignored, and this widget never becomes
        // active. So activation goes through Accessibility when it is granted,
        // and through Launch Services (what `open -a` does) when it is not.
        // Prompt at most once per launch: the prompt opens System Settings, and
        // doing that on every click buries the window the user asked for.
        let prompt = !hasPrompted
        hasPrompted = true
        if isTrusted(prompt: prompt) {
            raiseWindow(of: app, cwd: session.cwd)
            let axApp = AXUIElementCreateApplication(app.processIdentifier)
            let result = AXUIElementSetAttributeValue(axApp, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            log.notice("set frontmost via Accessibility: \(result.rawValue)")
            if result == .success { return true }
        } else {
            log.notice("Accessibility not granted; activating app only")
        }
        activateViaLaunchServices(app)
        return true
    }

    private static func activateViaLaunchServices(_ app: NSRunningApplication) {
        guard let url = app.bundleURL else {
            app.activate(options: [.activateIgnoringOtherApps])
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            if let error = error {
                log.error("Launch Services activation failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: - Editor windows

    /// Application Support folder of each VS Code–family editor, by bundle id.
    private static let editorSupportFolders: [String: String] = [
        "com.todesktop.230313mzl4w4u92": "Cursor",
        "com.microsoft.VSCode": "Code",
        "com.microsoft.VSCodeInsiders": "Code - Insiders",
        "com.vscodium": "VSCodium",
    ]

    /// Reopens the editor folder containing `cwd`, which focuses its window.
    private static func focusEditorWindow(of app: NSRunningApplication, cwd: String) -> Bool {
        guard let bundleId = app.bundleIdentifier,
              let supportFolder = editorSupportFolders[bundleId],
              let appURL = app.bundleURL else { return false }

        let storage = EditorWindows.storageURL(supportFolder: supportFolder)
        guard let data = try? Data(contentsOf: storage) else {
            log.error("could not read \(storage.path, privacy: .public)")
            return false
        }
        let folders = EditorWindows.openFolders(fromStorage: data)
        guard let folder = EditorWindows.folder(containing: cwd, among: folders) else {
            log.notice("no open editor folder contains \(cwd, privacy: .public); open: \(folders.joined(separator: " | "), privacy: .public)")
            return false
        }
        log.notice("reopening editor folder \(folder, privacy: .public)")

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(
            [URL(fileURLWithPath: folder, isDirectory: true)],
            withApplicationAt: appURL,
            configuration: configuration
        ) { _, error in
            if let error = error {
                log.error("reopening folder failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        return true
    }

    // MARK: - App

    /// The nearest ancestor of `pid` that is a regular, Dock-visible app.
    /// Helper processes along the way (a terminal host, a shell) are skipped.
    static func hostingApp(of pid: Int32) -> NSRunningApplication? {
        var current = pid
        for _ in 0..<32 {
            if let app = NSRunningApplication(processIdentifier: current),
               app.activationPolicy == .regular {
                return app
            }
            guard let parent = parentPid(of: current), parent > 1 else { return nil }
            current = parent
        }
        return nil
    }

    private static func parentPid(of pid: Int32) -> Int32? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        // A vanished process yields rc == 0 with size == 0, so size must be checked.
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }

    // MARK: - Window

    private static func isTrusted(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    /// Raises the app's window whose title best matches the session's directory.
    /// Windows on another Space are not listed by Accessibility, so those fall
    /// back to plain app activation.
    private static func raiseWindow(of app: NSRunningApplication, cwd: String) {
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value)
        guard status == .success, let windows = value as? [AXUIElement], !windows.isEmpty else {
            log.error("could not list windows: \(status.rawValue)")
            return
        }

        let titles = windows.map { title(of: $0) ?? "" }
        log.notice("windows: \(titles.joined(separator: " | "), privacy: .public)")
        guard let index = WindowTitleMatcher.bestMatch(cwd: cwd, titles: titles) else {
            log.notice("no window title matches \(cwd, privacy: .public)")
            return
        }
        log.notice("raising window \(index): \(titles[index], privacy: .public)")

        let window = windows[index]
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    }

    private static func title(of window: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }
}
