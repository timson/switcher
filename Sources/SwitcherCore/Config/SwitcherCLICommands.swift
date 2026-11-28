import Foundation

/// Distributed notification names used by the `switcher` CLI to control a running `Switcher.app` instance.
public enum SwitcherIPCNotification {
    public static let pause = Notification.Name("com.switcher.app.cli.pause")
    public static let resume = Notification.Name("com.switcher.app.cli.resume")
    public static let togglePause = Notification.Name("com.switcher.app.cli.togglePause")
    public static let reloadConfig = Notification.Name("com.switcher.app.cli.reloadConfig")
}

/// Parsed CLI subcommand for the `switcher` command-line interface.
public enum SwitcherCLICommand: Equatable, Sendable {
    case status(json: Bool)
    case setLanguage(SupportedLanguage)
    case cycle
    case pause
    case resume
    case togglePause
    case doctor
    case configPath
    case configExport(path: String?)
    case configImport(path: String?)
    case version
    case help
    case invalid(String)

    /// Recognizes whether `arguments` (excluding `argv[0]`) represent a CLI invocation rather than a GUI launch.
    public static func isCLIInvocation(arguments: [String]) -> Bool {
        // Ignore macOS LaunchServices `-psn_*` or Apple persistence flags.
        let meaningful = arguments.filter { !$0.hasPrefix("-psn_") && !$0.hasPrefix("-NSDocumentRevisions") && !$0.hasPrefix("-Apple") }
        guard let first = meaningful.first else { return false }
        let knownHeads: Set<String> = [
            "status", "set", "cycle", "pause", "resume", "toggle-pause",
            "doctor", "config", "version", "help", "--help", "-h", "--version", "-v"
        ]
        return knownHeads.contains(first.lowercased())
    }

    public static func parse(arguments: [String]) -> SwitcherCLICommand {
        let args = arguments.filter { !$0.hasPrefix("-psn_") }
        guard let first = args.first?.lowercased() else {
            return .help
        }
        let rest = Array(args.dropFirst())

        switch first {
        case "status":
            let json = rest.contains("--json") || rest.contains("-j")
            return .status(json: json)

        case "set":
            guard let rawLang = rest.first?.lowercased() else {
                return .invalid("Missing language code. Usage: switcher set <en|ru|he|uk|ar|de|fr|es|pl>")
            }
            if let lang = SupportedLanguage(rawValue: rawLang) {
                return .setLanguage(lang)
            }
            return .invalid("Unsupported language '\(rawLang)'. Supported: \(SupportedLanguage.allCases.map(\.rawValue).joined(separator: ", "))")

        case "cycle":
            return .cycle

        case "pause":
            return .pause

        case "resume":
            return .resume

        case "toggle-pause", "toggle":
            return .togglePause

        case "doctor":
            return .doctor

        case "config":
            guard let sub = rest.first?.lowercased() else {
                return .invalid("Missing config subcommand. Usage: switcher config <path|export|import> [file]")
            }
            let optionalPath = rest.dropFirst().first
            switch sub {
            case "path": return .configPath
            case "export": return .configExport(path: optionalPath)
            case "import": return .configImport(path: optionalPath)
            default: return .invalid("Unknown config subcommand '\(sub)'. Expected: path, export, or import.")
            }

        case "version", "--version", "-v":
            return .version

        case "help", "--help", "-h":
            return .help

        default:
            return .invalid("Unknown command '\(first)'. Run 'switcher help' for usage.")
        }
    }
}
