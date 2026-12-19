import Foundation

public struct ToolOutput: Sendable {
    fileprivate let result: CallTool.Result

    public static func text(_ text: String) -> Self {
        Self(result: .text(text))
    }

    public static func json(_ value: some Encodable) throws -> Self {
        let data = try JSONEncoder().encode(value)
        return .text(String(decoding: data, as: UTF8.self))
    }

    public static func structured(_ value: some Encodable, text: String? = nil) throws -> Self {
        let data = try JSONEncoder().encode(value)
        let structured = try JSONDecoder().decode(Value.self, from: data)
        guard structured.objectValue != nil else { throw MCPKitServerError.invalidStructuredOutput }
        return Self(result: .init(
            content: [.text(text ?? String(decoding: data, as: UTF8.self))],
            structuredContent: structured
        ))
    }

    public static func image(_ data: Data, mimeType: String) -> Self {
        Self(result: .image(data, mimeType: mimeType))
    }

    public static func content(_ content: [MCP.Tool.Content]) -> Self {
        Self(result: .init(content: content))
    }
}

public struct ToolContext: Sendable {
    fileprivate let context: Server.HandlerContext

    public func progress(_ progress: Double, total: Double? = nil, message: String? = nil) async {
        do {
            try await context.reportProgress(progress, total: total, message: message)
        } catch {
            FileHandle.standardError.write(Data("MCPKitServer progress: \(error.localizedDescription)\n".utf8))
        }
    }
}

public struct Tool: Sendable {
    let name: String
    let description: String
    let annotations: MCP.Tool.Annotations
    let schema: @Sendable () throws -> Value
    typealias Handler = @Sendable ([String: Value], ToolContext) async throws -> ToolOutput
    let invoke: Handler

    public init(
        _ name: String,
        _ description: String,
        handler: @escaping @Sendable (ToolContext) async throws -> ToolOutput
    ) {
        self.init(name, description, annotations: [], handler: handler)
    }

    public init(
        _ name: String,
        _ description: String,
        annotations: MCP.Tool.Annotations,
        handler: @escaping @Sendable (ToolContext) async throws -> ToolOutput
    ) {
        self.name = name
        self.description = description
        self.annotations = annotations
        schema = { .object([
            "type": .string("object"), "properties": .object([:]), "required": .array([]),
            "additionalProperties": .bool(false)
        ]) }
        invoke = { _, context in try await handler(context) }
    }

    public init<Input: ToolInput>(
        _ name: String,
        _ description: String,
        input: Input.Type,
        handler: @escaping @Sendable (Input) async throws -> ToolOutput
    ) {
        self.init(name, description, input: input, annotations: [], handler: handler)
    }

    public init<Input: ToolInput>(
        _ name: String,
        _ description: String,
        input: Input.Type,
        annotations: MCP.Tool.Annotations,
        handler: @escaping @Sendable (Input) async throws -> ToolOutput
    ) {
        self.init(name, description, input: input, annotations: annotations) { arguments, _ in try await handler(arguments) }
    }

    public init<Input: ToolInput>(
        _ name: String,
        _ description: String,
        input: Input.Type,
        handler: @escaping @Sendable (Input, ToolContext) async throws -> ToolOutput
    ) {
        self.init(name, description, input: input, annotations: [], handler: handler)
    }

    public init<Input: ToolInput>(
        _ name: String,
        _ description: String,
        input: Input.Type,
        annotations: MCP.Tool.Annotations,
        handler: @escaping @Sendable (Input, ToolContext) async throws -> ToolOutput
    ) {
        self.name = name
        self.description = description
        self.annotations = annotations
        schema = { try input.inputSchema() }
        invoke = { arguments, context in
            try await handler(input.decodeArguments(arguments), context)
        }
    }
}

@resultBuilder
public enum ToolBuilder {
    public static func buildBlock(_ tools: Tool...) -> [Tool] { tools }
}

public struct MCPServer: Sendable {
    private let server: Server
    private let tools: [(definition: MCP.Tool, invoke: Tool.Handler)]

    public init(
        name: String,
        version: String,
        instructions: String? = nil,
        @ToolBuilder tools: () -> [Tool]
    ) throws {
        let declarations = tools()
        var names: Set<String> = []
        for tool in declarations {
            guard names.insert(tool.name).inserted else { throw MCPKitServerError.duplicateTool(tool.name) }
        }
        self.tools = try declarations.map { tool in
            do {
                let definition = MCP.Tool(
                    name: tool.name, description: tool.description,
                    inputSchema: try tool.schema(), annotations: tool.annotations
                )
                return (definition, tool.invoke)
            } catch {
                throw MCPKitServerError.unsupportedInput(tool: tool.name, reason: error.localizedDescription)
            }
        }
        server = Server(name: name, version: version, instructions: instructions, capabilities: .init(tools: .init()))
    }

    public func start(transport: any Transport) async throws {
        // The SDK installs the tools handlers only on the first addTool call.
        if tools.isEmpty {
            await server.setHandler(for: ListTools.self) { _, _ in .init(tools: []) }
            await server.setHandler(for: CallTool.self) { _, _ in
                throw MCPError.invalidParams("No tools are registered")
            }
        }
        for (definition, invoke) in tools {
            await server.addTool(definition) { arguments, context in
                do {
                    try SchemaValidator.validate(.object(arguments), against: definition.inputSchema)
                    return try await invoke(arguments, ToolContext(context: context)).result
                } catch let error as CancellationError {
                    throw error
                } catch {
                    return .error((error as? any LocalizedError)?.errorDescription ?? String(describing: error))
                }
            }
        }
        try await server.start(transport: transport)
    }

    public func stop() async { await server.stop() }

    public func runStdio() async throws {
        try await start(transport: StdioTransport())
        try await withTaskCancellationHandler {
            try await server.waitUntilFinished()
        } onCancel: {
            Task { await server.stop() }
        }
        await server.stop()
    }
}

struct ArgumentFailure: LocalizedError {
    let errorDescription: String?

    init(path: String, reason: String) {
        errorDescription = "Invalid arguments at \(path): \(reason)"
    }

    init(_ error: DecodingError) {
        let path: [any CodingKey]
        let reason: String
        switch error {
        case .keyNotFound(let key, let context):
            path = context.codingPath + [key]
            reason = "Required field is missing"
        case .typeMismatch(let type, let context):
            path = context.codingPath
            reason = "Expected \(type). \(context.debugDescription)"
        case .valueNotFound(let type, let context):
            path = context.codingPath
            reason = "Expected \(type), received null"
        case .dataCorrupted(let context):
            path = context.codingPath
            reason = context.debugDescription
        @unknown default:
            path = []
            reason = error.localizedDescription
        }
        let field = path.map(\.stringValue).joined(separator: ".")
        self.init(path: field.isEmpty ? "<root>" : field, reason: reason)
    }
}
