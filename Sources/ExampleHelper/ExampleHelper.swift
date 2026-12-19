import MCPKitServer

enum Format: String, ToolInputEnum { case png, jpeg }

struct RenderArgs: ToolInput {
    let frame: Int
    let format: Format?

    static let descriptions = [
        "frame": "Select a frame from 0 to 239.",
        "format": "Select png or jpeg. The default is png."
    ]
    static let constraints: [String: [SchemaConstraint]] = ["frame": [.range(0...239)]]
}

@main
struct Helper {
    static func main() async throws {
        let hints = MCP.Tool.Annotations(
            readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false
        )
        try await MCPServer(name: "filmcraft", version: "1.0", instructions: "Preview the Alpine Lake clip.") {
            Tool("ping", "Check the connection.", annotations: hints) { _ in
                .text("pong")
            }
            Tool("clip_info", "Read the frame count and frame rate.", annotations: hints) { _ in
                try .structured(["frames": 240, "fps": 24], text: "Alpine Lake has 240 frames at 24 fps.")
            }
            Tool("render_frame", "Render one frame of Alpine Lake.", input: RenderArgs.self, annotations: hints) { args, context in
                let format = args.format ?? .png
                await context.progress(0, total: 1, message: "Rendering the frame")
                let data = try Landscape.render(frame: args.frame, format: format)
                await context.progress(1, total: 1, message: "Frame complete")
                return .image(data, mimeType: "image/" + format.rawValue)
            }
        }.runStdio()
    }
}
