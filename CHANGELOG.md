# Changelog

## Unreleased

- Add [FilmCraft](Examples/FilmCraft/README.md), a macOS app with a local helper and a practice mode.
- Make `render_frame` in ExampleHelper return a PNG or JPEG image. Add `clip_info` and retain `ping`.
- Check the packaged demo over stdio in CI.

## 1.0.1 — 2026-12-19

- Fix [#1](https://github.com/beshkenadze/mcp-kit/issues/1). A missing or misdirected helper link now gives `.outdated`.
- Report `.unavailable` if the bundled helper is missing or cannot run.
- Keep `status()` read-only. Use `reconcile()` to restore the shared link for all connected agents.

## 1.0.0 — 2026-12-19

This release requires macOS 15 or later and Swift 6.2.3 or later.
MCPKitServer uses the official Swift SDK for MCP 1.0.0. The previous version used SDK 0.12.1.
The SDK now registers tools and reports progress for each request.
MCPKit keeps its tool initializers, schema checks, field diagnostics and output methods.

If your code uses the SDK directly, apply these changes.

| Task | SDK 1.0 API |
| --- | --- |
| Specify empty annotations | Use `[]`. |
| Create a text block | Use `.text("hello")`. |
| Create an image or audio block | Supply raw `Data`. |
| Specify metadata | Use the Swift label `meta:`. The protocol still uses `_meta`. |
| Read a tool result | Use `client.callTool(name:arguments:)`. It returns `CallTool.Result`, including `structuredContent`. |
| Read a number | Use `Value.numberValue`. Data URLs remain strings. |

## 0.4.0 — 2026-11-09

### Agent connections

- Add `MCPIntegration.legacyCommands`. The default empty array preserves the original initializer and ownership rules.
- Match only exact command paths from a previous installer. Ignore empty strings. An entry without a command remains foreign.
- Report previous commands as outdated. Adopt them through `connect()` or `reconcile()` without force. Remove them with `disconnect()`.
- Check ownership again inside the writer. Report a conflict if another process replaces the entry with a foreign command.
- Check files and skills before creating resources. Preserve user fields and TOML subtables on owned entries.
- Replace a foreign JSON or TOML entry completely when the caller requests force.
- Leave matching files and backups unchanged. The check includes the managed transport type.
- Keep shared resources while another owned entry needs them. Disconnect does not recreate a file that disappeared.
- Check skill contents with SHA-256 digests. Repair changed files even when the app version stays the same.
- Mark older skill copies as outdated until repair adds a digest.
- Use one field list for managed TOML values. Read bundle metadata and the agent registry once per operation.
- Test all three agents under Swift 6 strict concurrency. The tests cover ownership races, exact matches, legacy commands and shared resources.

### Tools

- Require a JSON object for `ToolOutput.structured`. Arrays, scalars and null cause `MCPKitServerError.invalidStructuredOutput`.
- Add `ToolInput.inputSchema()` and `ToolInput.validate(_:)`. These methods use the same schema and decoding checks as the server.
- Omit `minLength` and `minItems` for zero minimums. Keep positive minimums, maximums, validation and duplicate checks.

## 0.3.0 — 2026-11-09

- Add `MCP.Tool.Annotations` to each handler form. Retain the 0.2.0 initializers, explicit false hints and titles.
- Add `ToolOutput.structured(_:text:)`. The result includes structured data and either custom text or JSON text. Other output methods retain their behavior.
- Add `ToolInput.constraints` with inclusive limits for numbers, string lengths and array sizes. Reject invalid declarations during server creation.
- Check raw arguments against the published schema before decoding. Check types, required fields, enum values, bounds and object keys at each level.
- Allow arbitrary dictionary keys. Check each dictionary value.
- Reject explicit nulls, including optional fields. Report field paths in tool errors.
- Return the protocol error `invalidParams` for unknown tools.
- Keep agent integration unchanged. Retain Swift 6 strict concurrency and compatibility with SDK 0.12.1.
