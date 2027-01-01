import os

public enum Log {
    private static let subsystem = "dev.agentterminal.app"

    public static let app = Logger(subsystem: subsystem, category: "app")
    public static let terminal = Logger(subsystem: subsystem, category: "terminal")
    public static let hooks = Logger(subsystem: subsystem, category: "hooks")
    public static let status = Logger(subsystem: subsystem, category: "status")
    public static let alerts = Logger(subsystem: subsystem, category: "alerts")
    public static let inbox = Logger(subsystem: subsystem, category: "inbox")
    public static let queue = Logger(subsystem: subsystem, category: "queue")
    public static let settings = Logger(subsystem: subsystem, category: "settings")
    public static let layouts = Logger(subsystem: subsystem, category: "layouts")
    public static let git = Logger(subsystem: subsystem, category: "git")
    public static let browser = Logger(subsystem: subsystem, category: "browser")
    public static let updates = Logger(subsystem: subsystem, category: "updates")
}