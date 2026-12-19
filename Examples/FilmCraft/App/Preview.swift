import Foundation
import MCPKitServer

struct DemoError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Use the same pipes and MCP requests as an external agent.
enum Preview {
    static func withClient<T: Sendable>(
        helper: URL, _ operation: @Sendable (Client) async throws -> T
    ) async throws -> T {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = helper
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        defer {
            try? input.fileHandleForWriting.close()
            try? output.fileHandleForReading.close()
        }
        let transport = StdioTransport(
            input: .init(rawValue: output.fileHandleForReading.fileDescriptor),
            output: .init(rawValue: input.fileHandleForWriting.fileDescriptor)
        )
        let client = Client(name: "FilmCraft", version: "1.0")
        do {
            _ = try await client.connect(transport: transport)
            let result = try await operation(client)
            await client.disconnect()
            return result
        } catch {
            await client.disconnect()
            if process.isRunning { process.terminate() }
            throw error
        }
    }

    static func render(helper: URL, frame: Int, format: String) async throws -> Data {
        try await withClient(helper: helper) { client in
            let result = try await client.callTool(
                name: "render_frame", arguments: ["frame": .int(frame), "format": .string(format)]
            )
            guard !result.isError, case .image(let bytes, let mime, _, _) = result.content.first,
                  mime == "image/" + format else {
                throw DemoError(result.content.first?.textValue ?? "The helper did not return the requested image.")
            }
            return bytes
        }
    }
}
