import AgentCore
import Darwin
import Foundation

enum ProcessInspection {
    static func loginShellPath() -> String {
        let bufsize = sysconf(_SC_GETPW_R_SIZE_MAX)
        guard bufsize > 0 else { return "/bin/bash" }
        let buffer = UnsafeMutablePointer<CChar>.allocate(capacity: bufsize)
        defer { buffer.deallocate() }
        var password = passwd()
        var result: UnsafeMutablePointer<passwd>?
        if getpwuid_r(getuid(), &password, buffer, bufsize, &result) != 0 {
            return "/bin/bash"
        }
        return String(cString: password.pw_shell)
    }

    static func hasRunningCommand(shellPID: pid_t) -> Bool {
        !children(of: shellPID).isEmpty
    }

    /// The commands that have the keyboard now. A stopped one (Control-Z) is not among them: then the shell reads the keys.
    static func foregroundChildren(of shellPID: pid_t) -> Set<pid_t> {
        guard let shell = basicInfo(of: shellPID), shell.e_tpgid > 0 else { return [] }
        return Set(children(of: shellPID).filter { basicInfo(of: $0)?.pbi_pgid == shell.e_tpgid })
    }

    private static func children(of shellPID: pid_t) -> [pid_t] {
        guard shellPID > 0 else { return [] }
        var children = [pid_t](repeating: 0, count: 64)
        // Returns the number of children, not a byte count.
        let childCount = proc_listchildpids(
            shellPID,
            &children,
            Int32(children.count * MemoryLayout<pid_t>.size)
        )
        return Array(children.prefix(max(0, Int(childCount))))
    }

    private static func basicInfo(of pid: pid_t) -> proc_bsdinfo? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return info
    }

    static func workingDirectory(of pid: pid_t) -> String? {
        guard pid > 0 else { return nil }
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        let bytes = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size)
        guard bytes == size else { return nil }
        let path = withUnsafePointer(to: &info.pvi_cdir.vip_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        return path.isEmpty ? nil : path
    }
}

enum ShellEnvironment {
    static let term = "xterm-256color"
    static let colorTerm = "truecolor"

    static func variables(
        from inherited: [String: String] = ProcessInfo.processInfo.environment,
        socketPath: String? = nil,
        paneID: PaneID? = nil
    ) -> [String] {
        var environment = inherited
        environment["TERM"] = term
        environment["COLORTERM"] = colorTerm
        // Apps opened from the Dock get no language, which breaks accents and emoji in some programs.
        if ["LANG", "LC_ALL", "LC_CTYPE"].allSatisfy({ (environment[$0] ?? "").isEmpty }) {
            environment["LANG"] = "en_US.UTF-8"
        }
        if let socketPath, let paneID {
            environment[AgentTerminalHook.socketEnvironmentKey] = socketPath
            environment[AgentTerminalHook.paneEnvironmentKey] = paneID.rawValue.uuidString
        } else {
            environment.removeValue(forKey: AgentTerminalHook.socketEnvironmentKey)
            environment.removeValue(forKey: AgentTerminalHook.paneEnvironmentKey)
        }
        return environment.map { "\($0.key)=\($0.value)" }
    }

    static func loginArgument(for shellPath: String) -> String {
        let base = (shellPath as NSString).lastPathComponent
        return "-\(base)"
    }
}