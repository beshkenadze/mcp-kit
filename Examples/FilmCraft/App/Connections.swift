import Foundation
import MCPKit

enum FilmCraft {
    static let helperPath = "Contents/Helpers/filmcraft-cli"
    static let helper = Bundle.main.bundleURL.appendingPathComponent(helperPath)
    static let integration = MCPIntegration(
        name: "filmcraft",
        displayName: "FilmCraft",
        helper: .bundled(helperPath),
        skills: [.bundled("Contents/Resources/Skills/filmcraft")]
    )
}

/// Give each practice session its own agent files. Never remove a live command.
final class Practice {
    let home: URL
    let kit: MCPKit
    var link: URL {
        home.appendingPathComponent("Library/Application Support/app.filmcraft.demo/mcp-kit/bin/filmcraft")
    }

    init() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FilmCraft-\(UUID())")
        let files = FileManager.default
        try files.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            for directory in [".claude", ".codex"] {
                try files.createDirectory(at: root.appendingPathComponent(directory), withIntermediateDirectories: false)
            }
        } catch {
            try? files.removeItem(at: root)
            throw error
        }
        home = root
        let environment = MCPEnvironment(home: root, bundleURL: Bundle.main.bundleURL, applicationInstalled: { _ in true })
        kit = MCPKit(FilmCraft.integration, environment: environment)
    }

    func removeTestLink() throws {
        _ = try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
        try FileManager.default.removeItem(at: link)
    }

    func clean() { try? FileManager.default.removeItem(at: home) }
}

extension AgentID {
    var title: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .claudeDesktop: "Claude Desktop"
        case .codex: "Codex"
        }
    }
}

extension AgentStatus {
    var label: String {
        switch self {
        case .agentNotFound: "Not installed"
        case .connected: "Connected"
        case .disconnected: "Disconnected"
        case .outdated: "Needs repair"
        case .conflict: "Name conflict"
        case .unavailable: "Unavailable"
        }
    }
}
