import AppKit
import Darwin

@MainActor func testActions() throws {
    testAutomationAccess()
    // Compile the four fixed automation commands. Never run them in the test suite.
    let scripted = SystemAction.allCases.filter { SystemActions.script(for: $0) != nil }
    precondition(Set(scripted) == [.emptyTrash, .toggleTheme, .darkMode, .lightMode])
    for action in scripted {
        guard let source = SystemActions.script(for: action),
            let script = NSAppleScript(source: source)
        else { preconditionFailure("Missing AppleScript for \(action)") }
        var error: NSDictionary?
        let compiled = script.compileAndReturnError(&error)
        precondition(compiled, "Invalid AppleScript for \(action)")
    }
    precondition(SystemActions.script(for: .darkMode)?.contains("set dark mode to true") == true)
    precondition(SystemActions.script(for: .lightMode)?.contains("set dark mode to false") == true)
    precondition(SystemActions.script(for: .toggleTheme)?.contains("to not dark mode") == true)

    let preview = DictionaryLookup.preview("word noun 1 example. 2 next. • note PHRASES [aside]another")
    precondition(preview == "word noun\n1 example.\n2 next.\n• note\nPHRASES\n[aside]\nanother")

    // Dictionary receives one escaped term, even for Unicode and URL delimiters.
    for word in ["苹果", "café", "apple pie", "😀", "C++", "a/b?c#d:e@f%"] {
        guard let url = DictionaryLookup.url(for: " \(word)\n") else {
            preconditionFailure("Could not build a Dictionary URL")
        }
        precondition(url.scheme == "dict" && url.user == nil && url.port == nil)
        precondition(url.query == nil && url.fragment == nil && url.path.isEmpty)
        let escaped = url.absoluteString.dropFirst("dict://".count)
        precondition(String(escaped).removingPercentEncoding == word)
    }
    for invalid in ["", " \n", "a\u{0}b", String(repeating: "x", count: 513)] {
        precondition(DictionaryLookup.url(for: invalid) == nil)
    }

    // An app can ignore the SIGTERM that AppKit uses for forceTerminate().
    precondition(ProcessManager.signal(isApplication: true, force: false) == nil)
    precondition(ProcessManager.signal(isApplication: true, force: true) == SIGKILL)
    let directory = URL.temporaryDirectory.appending(path: "AirActions-\(UUID())")
    let board = NSPasteboard.withUniqueName()
    let preferences = Preferences(
        defaults: MemoryDefaults(), directory: directory, pasteboard: board,
        routing: TestAudioRouting(), cameraRouting: TestAudioRouting())
    let launcher = Launcher(preferences)
    defer {
        launcher.hide()
        launcher.panel.results.stop()
        preferences.history?.stop()
        board.releaseGlobally()
        try? FileManager.default.removeItem(at: directory)
    }
    launcher.index()
    for command in ["kill", "quit"] {
        try testChildTermination(launcher, command: command, force: false)
        try testChildTermination(launcher, command: command, force: true)
    }
}

// Exercise the status and error mappings without asking macOS about any installed app.
private func testAutomationAccess() {
    precondition(AutomationAccess(status: 0) == .allowed)
    precondition(AutomationAccess(status: -1_743) == .denied)
    precondition(AutomationAccess(status: -1_744) == .notDetermined)
    precondition(AutomationAccess(status: -600) == .unknown)  // Target is not running.
    precondition(AutomationAccess(status: -1_712) == .unknown)
    precondition(MacActionFailure("Other error").automationTarget == nil)
    for action in [SystemAction.emptyTrash, .toggleTheme, .lightMode, .darkMode] {
        let target: AutomationTarget = action == .emptyTrash ? .finder : .systemEvents
        let id = action == .emptyTrash ? "com.apple.finder" : "com.apple.systemevents"
        precondition(target.rawValue == id && SystemActions.script(for: action)?.contains(id) == true)
        for code in [-1_743, -1_744] {
            let failure = SystemActions.automationError(for: action, code: code)
            precondition(failure.automationTarget == target)
            precondition(failure.message.contains(action == .emptyTrash ? "Finder" : "System Events"))
            precondition(failure.message.contains("Automation"))
        }
        for code in [-128, -1_712, -600, -1_708] {
            precondition(SystemActions.automationError(for: action, code: code).automationTarget == nil)
        }
    }
}

@MainActor private func testChildTermination(_ launcher: Launcher, command: String, force: Bool) throws {
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/bin/sleep")
    child.arguments = ["10"]
    try child.run()
    defer {
        if child.isRunning { child.terminate() }
        child.waitUntilExit()
    }

    let pid = child.processIdentifier
    let entries = ProcessManager.snapshot()
    precondition(entries.allSatisfy { $0.pid > 1 && $0.pid != getpid() })
    guard let target = entries.first(where: { $0.pid == pid }) else {
        preconditionFailure("The disposable test process is missing")
    }
    precondition(target.name == "sleep" && !target.isApplication && target.memoryBytes > 0)
    precondition(ResultItem.processes([target], term: "sleep", appsOnly: true).first?.id == "note")
    precondition(ResultItem.processes([target], term: String(target.pid)).first?.id == target.id)
    var info = proc_taskallinfo()
    let size = Int32(MemoryLayout<proc_taskallinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &info, size) == size,
        info.pbsd.pbi_ppid == getpid(), child.isRunning
    else { preconditionFailure("Lost the disposable test process") }

    var other = info
    other.pbsd.pbi_uid &+= 1
    precondition(ProcessEntry(pid: pid, info: other, application: nil) == nil)
    other = info
    other.pbsd.pbi_ruid &+= 1
    precondition(ProcessEntry(pid: pid, info: other, application: nil) == nil)
    other = info
    other.pbsd.pbi_status = UInt32(SZOMB)
    precondition(ProcessEntry(pid: pid, info: other, application: nil) == nil)

    // Simulate PID reuse while the actual child is still alive.
    info.pbsd.pbi_start_tvsec -= 1
    guard let stale = ProcessEntry(pid: pid, info: info, application: nil) else {
        preconditionFailure("Could not create a stale process snapshot")
    }
    precondition(stale.id != target.id)
    do {
        try ProcessManager.requestTermination(stale, force: force)
        preconditionFailure("The stale process identity was accepted")
    } catch is MacActionFailure {
        precondition(child.isRunning)
    }

    // Supply only our disposable child, including in the app-only scope.
    func submit(_ operation: Operation, expectsPrompt: Bool) {
        launcher.query = .parse("\(command) \(pid)")
        precondition(launcher.query.scope == (command == "quit" ? "applications" : "processes"))
        launcher.setRows(ResultItem.processes([target], term: launcher.query.term))
        precondition(launcher.rows.first?.id == target.id)
        let hint = launcher.footer(launcher.rows[0]).hints.first { $0.command == operation }
        let title = operation == .force ? "Force Quit" : "Quit"
        precondition(hint?.title == title + (expectsPrompt ? "…" : ""))
        launcher.execute(operation)
    }

    let operation: Operation = force ? .force : .run
    let otherOperation: Operation = force ? .run : .force
    let rule: ConfirmationRule = force ? .forceQuit : .quit
    launcher.shown = true
    submit(operation, expectsPrompt: true)
    precondition(launcher.confirmation?.operation == operation && child.isRunning)
    launcher.execute(.cancel)
    launcher.preferences.confirmations[rule] = false
    defer { launcher.preferences.confirmations[rule] = true }
    submit(otherOperation, expectsPrompt: true)
    precondition(launcher.confirmation?.operation == otherOperation && child.isRunning)
    launcher.execute(.cancel)
    submit(operation, expectsPrompt: false)
    precondition(!launcher.shown && launcher.confirmation == nil)
    waitFor { !child.isRunning }
    child.waitUntilExit()
    precondition(child.terminationReason == .uncaughtSignal)
    precondition(child.terminationStatus == (force ? SIGKILL : SIGTERM))
}
