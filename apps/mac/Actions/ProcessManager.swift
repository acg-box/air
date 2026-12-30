import AppKit
import Darwin

struct ProcessEntry: Identifiable, Sendable {
    let pid: pid_t
    let name: String
    let memoryBytes: UInt64
    fileprivate let application: NSRunningApplication?
    fileprivate let command: String
    fileprivate let started: UInt64

    var id: String { "\(pid):\(started)" }
    var isApplication: Bool { application != nil }
    let isForegroundApp: Bool
    var appURL: URL? { application?.bundleURL }

    init?(pid: pid_t, info: proc_taskallinfo, application: NSRunningApplication?) {
        let bsd = info.pbsd
        let uid = getuid()
        guard pid > 1, pid != getpid(), bsd.pbi_pid == UInt32(pid),
            bsd.pbi_uid == uid, bsd.pbi_ruid == uid, bsd.pbi_start_tvsec > 0,
            bsd.pbi_flags & UInt32(PROC_FLAG_SYSTEM | PROC_FLAG_INEXIT) == 0,
            bsd.pbi_status != SZOMB
        else { return nil }

        self.pid = pid
        self.application = application
        isForegroundApp = application?.activationPolicy == .regular
        started = bsd.pbi_start_tvsec * 1_000_000 + bsd.pbi_start_tvusec
        memoryBytes = info.ptinfo.pti_resident_size
        let executable = Self.string(bsd.pbi_name)
        command = executable.isEmpty ? Self.string(bsd.pbi_comm) : executable
        guard !command.isEmpty else { return nil }
        name = application?.localizedName ?? command
    }

    private static func string<T>(_ bytes: T) -> String {
        withUnsafeBytes(of: bytes) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

enum ProcessManager {
    @concurrent static func list() async -> [ProcessEntry] {
        snapshot()
    }

    @concurrent static func terminate(_ entry: ProcessEntry, force: Bool) async throws {
        try Task.checkCancellation()
        try requestTermination(entry, force: force)
    }

    static func snapshot() -> [ProcessEntry] {
        let uid = getuid()
        let bytes = proc_listpids(UInt32(PROC_UID_ONLY), uid, nil, 0)
        guard bytes > 0 else { return [] }
        let stride = MemoryLayout<pid_t>.stride
        // Reserve room for processes that start between sizing and enumeration.
        var pids = [pid_t](repeating: 0, count: Int(bytes) / stride + 64)
        let used = pids.withUnsafeMutableBytes { buffer in
            proc_listpids(UInt32(PROC_UID_ONLY), uid, buffer.baseAddress, Int32(buffer.count))
        }
        guard used > 0 else { return [] }

        var apps = [pid_t: NSRunningApplication]()
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy != .prohibited {
            apps[app.processIdentifier] = app
        }
        return pids.prefix(Int(used) / stride).compactMap { pid in
            read(pid, application: apps[pid])
        }.sorted { lhs, rhs in
            if lhs.isForegroundApp != rhs.isForegroundApp { return lhs.isForegroundApp }
            if lhs.isApplication != rhs.isApplication { return lhs.isApplication }
            if lhs.memoryBytes != rhs.memoryBytes { return lhs.memoryBytes > rhs.memoryBytes }
            return lhs.pid < rhs.pid
        }
    }

    private static func read(_ pid: pid_t, application: NSRunningApplication?) -> ProcessEntry? {
        var info = proc_taskallinfo()
        let size = Int32(MemoryLayout<proc_taskallinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &info, size) == size else { return nil }
        return ProcessEntry(pid: pid, info: info, application: application)
    }

    // A normal app quit uses AppKit so the app can ask about unsaved work.
    // AppKit's forceTerminate can send SIGTERM, which an app can ignore.
    static func signal(isApplication: Bool, force: Bool) -> Int32? {
        if force { return SIGKILL }
        return isApplication ? nil : SIGTERM
    }

    static func requestTermination(_ entry: ProcessEntry, force: Bool) throws {
        if let app = entry.application {
            guard !app.isTerminated, app.isEqual(NSRunningApplication(processIdentifier: entry.pid))
            else { throw stale }
        }
        guard let signal = signal(isApplication: entry.isApplication, force: force) else {
            try revalidate(entry)
            guard entry.application?.terminate() == true else {
                throw MacActionFailure(tr("macOS refused the quit request for %@.", entry.name))
            }
            return
        }

        // Acquire the kernel identity before the final snapshot. A PID can be reused even
        // between a successful userspace check and signal delivery.
        var token = try auditToken(for: entry.pid)
        try revalidate(entry)
        let status = proc_signal_with_audittoken(&token, signal)
        guard status != 0 else { return }
        let code = status < 0 ? errno : status
        if code == ESRCH { throw stale }
        throw MacActionFailure(tr("macOS refused to stop %@ (%@).", entry.name, String(code)))
    }

    private static var stale: MacActionFailure {
        MacActionFailure(tr("The process changed or quit. Refresh the list."))
    }

    private static func revalidate(_ entry: ProcessEntry) throws {
        guard let current = read(entry.pid, application: nil),
            current.started == entry.started, current.command == entry.command
        else { throw stale }
    }

    private static func auditToken(for pid: pid_t) throws -> audit_token_t {
        var port = mach_port_name_t()
        guard task_name_for_pid(mach_task_self_, pid, &port) == KERN_SUCCESS else {
            if read(pid, application: nil) == nil { throw stale }
            throw MacActionFailure(tr("macOS denied access to this process. Try Activity Monitor."))
        }
        defer { mach_port_deallocate(mach_task_self_, port) }

        var token = audit_token_t()
        let size = MemoryLayout<audit_token_t>.stride / MemoryLayout<integer_t>.stride
        var count = mach_msg_type_number_t(size)
        let result = withUnsafeMutablePointer(to: &token) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: size) { buffer in
                task_info(port, task_flavor_t(TASK_AUDIT_TOKEN), buffer, &count)
            }
        }
        guard result == KERN_SUCCESS, count == size else { throw stale }
        return token
    }
}
