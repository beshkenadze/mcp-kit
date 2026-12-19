# Define a tool for a local helper

The [FilmCraft helper](../Sources/ExampleHelper/ExampleHelper.swift) serves three tools.
Use `ping` to check the connection, `clip_info` to read metadata and `render_frame` to request an image.

## Start with one tool

Create a Swift file in the command-line target. Add the `MCPKitServer` product to this target.
Use one entry point for the executable.

```swift
import MCPKitServer

@main
struct Helper {
    static func main() async throws {
        try await MCPServer(name: "filmcraft", version: "1.0") {
            Tool("ping", "Check the connection.") { _ in
                .text("pong")
            }
        }.runStdio()
    }
}
```

`runStdio()` starts the SDK transport. The server waits until the input closes or the task stops.
Reserve standard output for MCP messages. Write diagnostics to standard error.
For a custom transport, call `start(transport:)` and `stop()` on the same server.

Each tool needs a unique name. Duplicate names cause `MCPKitServerError.duplicateTool` during server creation.
MCPKitServer uses `Server.addTool` to register each tool with the SDK.
The SDK lists the tools in declaration order and routes each call by name.

## Describe the input

FilmCraft accepts frame numbers from 0 to 239. The caller can omit the format.

```swift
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
```

`ToolInput` requires `Decodable` and `Sendable`.
MCPKitServer runs your decoder with sample values to derive a JSON Schema.
A custom decoder must accept this traversal. Use known keys or supported collection types.

| Swift input | Schema or rule |
| --- | --- |
| `String`, `URL` | A string. A URL also has the URI format. |
| Signed and unsigned integers through 64 bits | An integer. Swift decoding checks the range of the target type. |
| `Float`, `Double`, `Bool` | A number or a Boolean. |
| A string enum with `ToolInputEnum` | A string from the list of raw values. |
| An array | Each element must match the element schema. |
| A dictionary with string keys | Each value must match the value schema. |
| A nested object | Each field must match the object schema. |
| A key that uses `decodeIfPresent` | The caller can omit the key. |

The root must be an object. Recursive types, unsupported shapes and single-value roots cause `unsupportedInput(tool:reason:)`.
An empty input uses an empty object.

### Set limits

Use the JSON field names in `descriptions` and `constraints`. Apply any renames from `CodingKeys` first.
Both dictionaries default to empty. Place a nested constraint on the nested `ToolInput` type.
This rule also applies to array elements and dictionary values. Dotted paths do not work.

| Constraint | Field type | JSON Schema keys |
| --- | --- | --- |
| `.range(0...239)` | Integer or number | `minimum`, `maximum` |
| `.length(1...80)` | String | `minLength`, `maxLength` |
| `.items(0...24)` | Array | `minItems`, `maxItems` |

Bounds include both endpoints. String length counts Unicode code points.
The schema omits a zero minimum for string length or array size. The effective minimum remains zero.

Server creation fails for unknown keys, incompatible types, negative sizes, nonfinite bounds or repeated constraints of the same kind.
The error identifies the tool and the reason.

## Return a frame

Add this declaration inside the server closure. The example uses the [FilmCraft renderer](../Sources/ExampleHelper/Landscape.swift).

```swift
Tool("render_frame", "Render one frame of Alpine Lake.", input: RenderArgs.self,
     annotations: [.readOnly, .nonDestructive]) { args, context in
    let format = args.format ?? .png
    await context.progress(0, total: 1, message: "Rendering the frame")
    let data = try Landscape.render(frame: args.frame, format: format)
    await context.progress(1, total: 1, message: "Frame complete")
    return .image(data, mimeType: "image/" + format.rawValue)
}
```

A handler can receive a context, a typed input, or both.
Progress messages require a `_meta.progressToken` on that call. The SDK uses the token from the current request.
MCPKitServer writes progress errors to standard error.

Every handler accepts optional `MCP.Tool.Annotations`.
You can specify `title`, `readOnlyHint`, `destructiveHint`, `idempotentHint` and `openWorldHint`.
Discovery preserves explicit `false` values. If you omit the annotations, the SDK uses an empty set.
Annotations give the agent information. The helper must enforce its own access rules.

### Choose the result format

| Return value | What the client receives |
| --- | --- |
| `.text("pong")` | One text block. |
| `try .json(value)` | JSON as text only. |
| `try .structured(value, text: caption)` | The JSON object in `structuredContent` and one text block. |
| `.image(data, mimeType: "image/png")` | An image block with the specified media type. |
| `.content(blocks)` | The supplied `[MCP.Tool.Content]` blocks. |

For structured output, use an `Encodable` value that produces a JSON object.
Arrays, scalars and null cause `MCPKitServerError.invalidStructuredOutput`.
If you omit `text`, the server uses the same JSON as text. An explicit empty string stays empty.

## Check the input without a server

```swift
let schema = try RenderArgs.inputSchema()
try RenderArgs.validate(["frame": .int(120), "format": .string("png")])
```

The server checks raw arguments against the schema from `tools/list` before it decodes the input.
The same checks apply to `validate`. This method also decodes the input but never calls the handler.

- Omitted arguments mean `{}`.
- Objects reject unknown keys. Dictionaries accept arbitrary string keys.
- The server rejects explicit `null`, including optional fields and collection elements.
- The server checks required fields, types, enum values and bounds at each level.

| Call | Expected result |
| --- | --- |
| `render_frame` with `{"frame":0}` | A PNG image. |
| `render_frame` with `{"frame":240}` | A tool error with the path `$.frame`. |
| `render_frame` with `{"frame":120,"format":null}` | A tool error with the path `$.format`. |
| A call to an unknown tool | A protocol error with code `-32602` (`invalidParams`). |

Invalid arguments and handler failures set `isError` to `true`.
For a thrown error, the server uses `LocalizedError.errorDescription` if available.
Otherwise it uses `String(describing: error)`. The server propagates cancellation separately.

Run the [FilmCraft check](../Examples/FilmCraft/README.md#check-the-app-without-a-window) to test the complete helper.
