import Foundation
import IconKeepCore

enum CLIHelp {
    static func usage(for command: String? = nil) -> String {
        guard let command else { return rootUsage }
        switch command {
        case "status":
            return """
            Usage: iconkeep status [--json] [--offline]
            Show managed icon counts, health breakdown, and current IconKeep settings.
            """
        case "list", "ls", "verify":
            return """
            Usage: iconkeep list [--json] [--offline]
            Inspect all managed application icons and report whether each is healthy, broken, or missing.
            """
        case "heal":
            return """
            Usage: iconkeep heal [--app <app-path>] [--refresh] [--json] [--offline]
            Repair managed custom icons that were reset by application updates (never prompts for elevation).
            """
        case "set":
            return """
            Usage: iconkeep set <app-path> <image-path> [--non-interactive] [--json] [--offline]
            Apply and archive a custom icon (.icns, .png, .jpg, .tiff, .heic) to an application bundle.
            With --non-interactive, fails immediately if administrator authorization would be required.
            """
        case "restore":
            return """
            Usage: iconkeep restore <app-path> [--non-interactive] [--json] [--offline]
            Restore an application's original icon and remove it from IconKeep management.
            """
        case "export":
            return """
            Usage: iconkeep export <backup-dir> [--json] [--offline]
            Export all managed custom icons and manifest.json to a backup directory.
            """
        case "import":
            return """
            Usage: iconkeep import <backup-dir> [--non-interactive] [--json] [--offline]
            Import and re-apply custom icons from a backup directory created by 'iconkeep export'.
            """
        case "settings":
            return """
            Usage: iconkeep settings [flags] [--json] [--offline]

            Flags:
              --auto-heal <on|off>         Auto-repair broken icons when opening IconKeep
              --deep-compat <on|off>       Deep compatibility for unsigned bundles, Ghostty, and Kitty
              --appearance <system|light|dark>
              --language <system|en|zh-Hans>
            """
        case "reset":
            return """
            Usage: iconkeep reset [--remove-xdg] [--remove-cli] [--json] [--offline]
            Restore all managed icons and optionally remove XDG data directories or ~/.local/bin/iconkeep.
            """
        case "ui":
            return """
            Usage: iconkeep ui [settings]
            Open the IconKeep desktop window (or Settings window).
            """
        case "quit":
            return """
            Usage: iconkeep quit
            Quit the running IconKeep desktop window if open.
            """
        default:
            return rootUsage
        }
    }

    static let rootUsage = """
    \(AppIdentity.cliName) \(AppIdentity.version) - Persistent custom app icons for macOS

    USAGE:
      \(AppIdentity.cliName) <command> [options] [--json] [--offline] [--non-interactive]
      \(AppIdentity.cliName) help <command>

    COMMANDS:
      status                      Show overview of managed icons and settings
      ui [settings]               Open IconKeep window (or Settings)
      list | verify               Inspect health of all managed app icons
      heal [--app <path>] [--refresh]
                                  Repair broken custom icons and optionally refresh caches
      set <app> <image>           Apply and persist a custom icon for an app
      restore <app>               Restore an app's original icon
      export <dir>                Export managed custom icons and manifest to a folder
      import <dir>                Import and apply custom icons from a backup folder
      settings [flags]            Update preferences (--auto-heal, --deep-compat,
                                  --appearance, --language)
      reset [--remove-xdg] [--remove-cli]
                                  Restore all managed icons and revert system changes
      quit                        Quit running IconKeep app

    GLOBAL FLAGS:
      --json                      Emit structured JSON output (and JSON error objects on stderr)
      --offline                   Execute locally without contacting the running app
      --non-interactive           Fail immediately instead of prompting for administrator authorization
    """
}
