import Foundation
import ImageIO
import MCPKit
import MCPKitServer

extension Practice {
    /// Exercise the signed app, the installed skill, and a real process at the registered path.
    @MainActor
    func check() async throws {
        func check(_ condition: Bool, _ message: String) throws {
            if !condition { throw DemoError(message) }
        }
        for agent in AgentID.allCases {
            try check(await kit.status()[agent] == .disconnected, "Unexpected initial status for \(agent.title).")
            try await kit.connect(agent)
        }
        for path in [".claude/skills", ".agents/skills"] {
            let skill = home.appendingPathComponent(path + "/filmcraft/SKILL.md")
            try check(FileManager.default.fileExists(atPath: skill.path), "Missing skill at \(path).")
        }
        try removeTestLink()
        let broken = await kit.status()
        try check(broken.count == 3 && broken.values.allSatisfy { $0 == .outdated }, "The missing link did not change status.")
        try check(!FileManager.default.fileExists(atPath: link.path), "The status check changed the link.")
        try await kit.reconcile()
        try check(await kit.status().values.allSatisfy { $0 == .connected }, "Repair failed.")
        print("Agents: 3 connected after repair")

        try await Preview.withClient(helper: link) { client in
            let names = try await client.listTools().tools.map(\.name)
            guard Set(names) == ["ping", "clip_info", "render_frame"],
                  try await client.callTool(name: "ping").content.first?.textValue == "pong",
                  try await client.callTool(name: "clip_info").structuredContent == ["frames": 240, "fps": 24]
            else { throw DemoError("Unexpected tool list or response.") }
            let bad = try await client.callTool(name: "render_frame", arguments: ["frame": 240])
            guard bad.isError, bad.content.first?.textValue?.contains("$.frame") == true else {
                throw DemoError("The server did not reject frame 240.")
            }
        }
        print("Tools: ping, clip_info, render_frame")
        for (frame, format) in [(0, "png"), (120, "jpeg"), (239, "png")] {
            let data = try await Preview.render(helper: link, frame: frame, format: format)
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  image.width == 960, image.height == 540,
                  CGImageSourceGetType(source) as String? == "public." + format
            else { throw DemoError("Invalid \(format) image for frame \(frame).") }
        }
        print("Frames: 0, 120, 239 (960 x 540)")
        try await kit.disconnectAll()
        try check(await kit.status().values.allSatisfy { $0 == .disconnected }, "Disconnect failed.")
        try check(!FileManager.default.fileExists(atPath: link.path), "The helper link still exists.")
        print("Agents: 3 disconnected")
    }
}
