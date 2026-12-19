import Foundation
import Testing
import MCPKitServer

func withClient(
    _ server: MCPServer,
    protocolMode: Client.ProtocolMode = .automatic,
    _ body: (Client, Client.ConnectionInfo) async throws -> Void
) async throws {
    let transports = InMemoryTransport.makePair()
    let client = Client(name: "tests", version: "1", configuration: .init(protocolMode: protocolMode))
    try await server.start(transport: transports.server)
    do {
        let initialized = try await client.connect(transport: transports.client)
        try await body(client, initialized)
    } catch {
        await client.disconnect()
        await server.stop()
        throw error
    }
    await client.disconnect()
    await server.stop()
}

@Test func discoversAndCallsNoInputTool() async throws {
    let server = try MCPServer(name: "example", version: "1", instructions: "Use ping.") {
        Tool("ping", "Health check") { _ in .text("pong") }
    }
    try await withClient(server) { client, initialized in
        #expect(initialized.serverInfo?.name == "example")
        #expect(initialized.serverInfo?.version == "1")
        #expect(initialized.instructions == "Use ping.")
        #expect(initialized.capabilities.tools != nil)
        #expect(initialized.capabilities.resources == nil)
        #expect(initialized.capabilities.prompts == nil)
        let tools = try await client.listTools()
        #expect(tools.nextCursor == nil)
        #expect(tools.tools.count == 1)
        let tool = try #require(tools.tools.first)
        #expect(tool.name == "ping")
        #expect(tool.description == "Health check")
        #expect(tool.inputSchema == .object([
            "type": .string("object"), "properties": .object([:]), "required": .array([]), "additionalProperties": .bool(false)
        ]))
        let result = try await client.callTool(name: "ping")
        #expect(result.isError == false)
        #expect(result.content == [.text("pong")])
    }
}

@Test func emptyServerStillListsTools() async throws {
    let server = try MCPServer(name: "empty", version: "1") {}
    try await withClient(server) { client, initialized in
        #expect(initialized.capabilities.tools != nil)
        let list = try await client.listTools()
        #expect(list.tools.isEmpty)
        do {
            _ = try await client.callTool(name: "unknown")
            Issue.record("Expected a protocol error")
        } catch let error as MCPError {
            #expect(error.code == -32602)
        }
    }
}

@Test func restartingServerPreservesToolOrderAndHandlers() async throws {
    let server = try MCPServer(name: "restart", version: "1") {
        Tool("second", "Second") { _ in .text("two") }
        Tool("first", "First") { _ in .text("one") }
    }
    for mode: Client.ProtocolMode in [.handshake, .stateless(version: "2026-07-28")] {
        try await withClient(server, protocolMode: mode) { client, connection in
            #expect(connection.isStateless == (mode != .handshake))
            let list = try await client.listTools()
            #expect(list.tools.map(\.name) == ["second", "first"])
            let result = try await client.callTool(name: "first")
            #expect(result.content == [.text("one")])
        }
    }
}

struct CallArgs: ToolInput { let frame: Int }

@Test func originalToolInitializerReferencesRemainSourceCompatible() async throws {
    typealias ContextHandler = @Sendable (ToolContext) async throws -> ToolOutput
    typealias InputHandler = @Sendable (CallArgs) async throws -> ToolOutput
    typealias FullHandler = @Sendable (CallArgs, ToolContext) async throws -> ToolOutput
    let context: (String, String, @escaping ContextHandler) -> MCPKitServer.Tool = MCPKitServer.Tool.init
    let input: (String, String, CallArgs.Type, @escaping InputHandler) -> MCPKitServer.Tool = MCPKitServer.Tool.init
    let full: (String, String, CallArgs.Type, @escaping FullHandler) -> MCPKitServer.Tool = MCPKitServer.Tool.init
    let server = try MCPServer(name: "api", version: "1") {
        context("context", "Context", { _ in .text("context") })
        input("input", "Input", CallArgs.self, { _ in .text("input") })
        full("full", "Full", CallArgs.self, { _, _ in .text("full") })
    }
    try await withClient(server) { client, _ in
        for name in ["context", "input", "full"] {
            let result = try await client.callTool(name: name, arguments: name == "context" ? nil : ["frame": 1])
            #expect(result.isError == false)
            #expect(result.content == [.text(name)])
        }
    }
}

@Test func annotationsSurviveDiscoveryForEveryHandlerShape() async throws {
    let hints = MCP.Tool.Annotations(
        title: "Read frame", readOnlyHint: true, destructiveHint: false,
        idempotentHint: false, openWorldHint: false
    )
    let server = try MCPServer(name: "annotations", version: "1") {
        Tool("ping", "Ping", annotations: hints) { _ in .text("pong") }
        Tool("frame", "Frame", input: CallArgs.self, annotations: hints) { args in .text("\(args.frame)") }
        Tool("progress", "Progress", input: CallArgs.self, annotations: hints) { args, _ in .text("\(args.frame)") }
        Tool("default", "Default") { _ in .text("default") }
    }
    try await withClient(server) { client, _ in
        let tools = try await client.listTools().tools
        #expect(tools.count == 4)
        for tool in tools.prefix(3) {
            #expect(tool.annotations == hints)
            let wire = try JSONDecoder().decode(Value.self, from: JSONEncoder().encode(tool))
            #expect(wire.objectValue?["annotations"] == .object([
                "title": .string("Read frame"), "readOnlyHint": .bool(true),
                "destructiveHint": .bool(false), "idempotentHint": .bool(false), "openWorldHint": .bool(false)
            ]))
        }
        #expect(tools.last?.annotations.isEmpty == true)
    }
}

struct HandlerFailure: LocalizedError {
    var errorDescription: String? { "Render failed" }
}

@Test func callFailuresAreActionableAndUnknownToolsAreProtocolErrors() async throws {
    let server = try MCPServer(name: "errors", version: "1") {
        Tool("frame", "A frame", input: CallArgs.self) { args in .text("\(args.frame)") }
        Tool("fail", "Throws") { _ in throw HandlerFailure() }
    }
    try await withClient(server) { client, _ in
        for arguments: [String: Value] in [[:], ["frame": .string("wrong")], ["frame": .null]] {
            let result = try await client.callTool(name: "frame", arguments: arguments)
            #expect(result.isError == true)
            guard case .text(let text, _, _) = result.content.first else {
                Issue.record("Expected a text error")
                continue
            }
            #expect(text.contains("frame"))
            #expect(text.count > "frame".count)
        }
        let failure = try await client.callTool(name: "fail")
        #expect(failure.isError == true)
        #expect(failure.content == [.text("Render failed")])
        do {
            _ = try await client.callTool(name: "unknown")
            Issue.record("Expected a protocol error")
        } catch let error as MCPError {
            #expect(error.code == -32602)
        }
    }
}

struct JSONPayload: Encodable { let frame: Int; let label: String }

@Test func structuredOutputPreservesValueAndText() async throws {
    let payload = JSONPayload(frame: 3, label: "hello")
    let server = try MCPServer(name: "structured", version: "1") {
        Tool("automatic", "JSON fallback") { _ in try .structured(payload) }
        Tool("caption", "Custom text") { _ in try .structured(payload, text: "Rendered") }
        Tool("empty", "Empty text") { _ in try .structured(payload, text: "") }
    }
    try await withClient(server) { client, _ in
        let expected: Value = .object(["frame": .int(3), "label": .string("hello")])
        for name in ["automatic", "caption", "empty"] {
            let result = try await client.callTool(name: name)
            #expect(result.structuredContent == expected)
            #expect(result.isError == false)
            #expect(result.content.count == 1)
            let content = try #require(result.content.first)
            guard case .text(let text, _, _) = content else {
                Issue.record("Expected text fallback")
                continue
            }
            if name == "automatic" {
                #expect(try JSONDecoder().decode(Value.self, from: Data(text.utf8)) == expected)
            } else {
                #expect(text == (name == "caption" ? "Rendered" : ""))
            }
        }
    }
}

@Test func outputFormatsPreserveTheirContent() async throws {
    let bytes = Data([0, 1, 2, 255])
    let raw: [MCP.Tool.Content] = [
        .audio(Data("abc".utf8), mimeType: "audio/wav", meta: ["source": "raw"]),
        .text("caption")
    ]
    let server = try MCPServer(name: "outputs", version: "1") {
        Tool("json", "JSON") { _ in try .json(JSONPayload(frame: 3, label: "hello")) }
        Tool("image", "Image") { _ in .image(bytes, mimeType: "image/png") }
        Tool("raw", "Raw") { _ in .content(raw) }
    }
    try await withClient(server) { client, _ in
        let json = try await client.callTool(name: "json")
        guard case .text(let text, _, _) = json.content.first else {
            Issue.record("Expected JSON text")
            return
        }
        #expect(try JSONDecoder().decode(Value.self, from: Data(text.utf8)) == .object(["frame": .int(3), "label": .string("hello")]))
        #expect(json.isError == false)
        let image = try await client.callTool(name: "image")
        #expect(image.content == [.image(bytes, mimeType: "image/png")])
        let content = try await client.callTool(name: "raw")
        #expect(content.content == raw)
    }
}

@Test func duplicateToolNamesAreRejected() throws {
    do {
        _ = try MCPServer(name: "duplicates", version: "1") {
            Tool("ping", "First") { _ in .text("first") }
            Tool("ping", "Second") { _ in .text("second") }
        }
        Issue.record("Accepted duplicate tool names")
    } catch MCPKitServerError.duplicateTool(let name) {
        #expect(name == "ping")
    }
}

private enum LookupError: Error { case projectNotFound(String) }
private enum UndescribedError: LocalizedError { case missingDescription }

@Test func plainSwiftErrorReachesTheModel() async throws {
    let server = try MCPServer(name: "errors", version: "1") {
        Tool("fail", "Fails") { _ in throw LookupError.projectNotFound("demo") }
        Tool("undescribed", "No localized description") { _ in throw UndescribedError.missingDescription }
    }
    try await withClient(server) { client, _ in
        for (name, expected) in [
            ("fail", String(describing: LookupError.projectNotFound("demo"))),
            ("undescribed", String(describing: UndescribedError.missingDescription))
        ] {
            let result = try await client.callTool(name: name)
            #expect(result.isError == true)
            #expect(result.content == [.text(expected)])
        }
    }
}
