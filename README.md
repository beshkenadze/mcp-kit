# MCPKit

[![CI](https://github.com/beshkenadze/mcp-kit/actions/workflows/ci.yml/badge.svg)](https://github.com/beshkenadze/mcp-kit/actions/workflows/ci.yml)

**Add a Connect button for Claude Code, Claude Desktop and Codex to your macOS app.**
Users choose an agent in your app. They do not need to find a helper executable or edit JSON or TOML.

## What does MCPKit add to the Swift SDK?

The [Swift SDK for MCP](https://github.com/modelcontextprotocol/swift-sdk) implements the Model Context Protocol (MCP).
MCPKit manages the settings that tell each agent how to start your helper.

| Feature | Swift SDK | MCPKit |
| --- | :---: | :---: |
| Serve tools over stdio | + | + |
| Derive schemas from `Decodable` inputs | − | + |
| Register a helper with Claude and Codex | − | + |
| Detect conflicts and save backups | − | + |
| Check registration and helper links | − | + |
| Repair links after the app moves | − | + |
| Install local skills for Claude Code and Codex | − | + |
| Disconnect one agent and preserve shared files | − | + |

`+` Built in · `−` Requires custom code

If users manage their own settings, the SDK alone may be enough.
You provide the interface, the tool logic and the access rules in either case.

## Connect an existing server

Define the helper path once in your app. The agent starts the helper over stdio. No HTTP port is necessary.

```swift
import MCPKit

let kit = MCPKit(MCPIntegration(
    name: "filmcraft",
    displayName: "FilmCraft",
    helper: .bundled("Contents/Helpers/filmcraft-cli")
))
```

When the user confirms the connection, call one method.

```swift
let result = try await kit.connect(.codex)
```

For Claude Code or Claude Desktop, use `.claudeCode` or `.claudeDesktop`.
MCPKit writes the [format each agent expects](spec/README.md#read-the-entries).
It preserves unrelated settings and reports a conflict if another command uses the same name.

## What happens when the user moves the app?

Suppose the user connects two agents while FilmCraft is in Downloads.
The user then moves FilmCraft to Applications. A command that points directly into Downloads now fails.

MCPKit gives both agents the same stable link.
Call `try await kit.reconcile()` when your app starts.
MCPKit redirects the link to the new helper location. Neither agent needs a new configuration.

See the [app integration guide](docs/integration.md#respond-to-user-actions) for the code behind each action.

## Try FilmCraft

[FilmCraft](Examples/FilmCraft/README.md) lets you test both sides of the connection without an installed agent.
The preview calls the real helper. **Practice** uses temporary agent files.

![FilmCraft shows a frame of Alpine Lake and three practice agents.](docs/filmcraft.png)

Use macOS 15 or later and Swift 6.2.3 or later. Run these commands from the repository root.

```sh
./Examples/FilmCraft/build.sh
open .build/demo/FilmCraft.app
```

1. Keep **Practice** selected.
2. Click **Connect** beside Codex.
3. Click **Connect** beside Claude Desktop.
4. Click **Remove test link**. Both agents now show **Needs repair**.
5. Click **Repair** once. Both agents show **Connected**. Claude Code stays disconnected.

To see what a user can do next, [connect an installed agent](Examples/FilmCraft/README.md#connect-an-installed-agent).
Restart the agent. Ask it to render a frame while FilmCraft is closed.

> Use FilmCraft to render frame 120 of Alpine Lake as a PNG. Show the image.

## Add MCPKit to your app

The app that edits agent files must run without App Sandbox.
Add this dependency to `Package.swift`.

```swift
.package(url: "https://github.com/beshkenadze/mcp-kit.git", from: "1.0.1")
```

| Target | SwiftPM dependency | Purpose |
| --- | --- | --- |
| macOS app | `.product(name: "MCPKit", package: "mcp-kit")` | Register the helper, install skills and repair connections. |
| Command-line helper | `.product(name: "MCPKitServer", package: "mcp-kit")` | Define tools, check arguments and serve requests over stdio. |

Only `MCPKitServer` depends on the [Swift SDK for MCP](https://github.com/modelcontextprotocol/swift-sdk).
It re-exports the `MCP` module. You do not need a separate SDK dependency.
FilmCraft also uses `MCPKitServer` in the app because its preview acts as an MCP client.

For macOS 14, use MCPKit 0.4.0 with SDK 0.12.1. See the [migration notes](CHANGELOG.md#100--2026-12-19) for SDK changes.

## Follow one tool call

1. [The app](Examples/FilmCraft/App/Connections.swift) specifies the helper path inside `FilmCraft.app`.
2. [The client](Examples/FilmCraft/App/Preview.swift) starts the helper and calls `render_frame`.
3. [The server](Sources/ExampleHelper/ExampleHelper.swift) checks the frame number and the format.
4. [The renderer](Sources/ExampleHelper/Landscape.swift) draws the image in memory. The server sends the image to the client.

## Guides

- [Build and test FilmCraft](Examples/FilmCraft/README.md)
- [Embed the helper and manage agent connections](docs/integration.md)
- [Define tools and check their input](docs/tools.md)
- [Check agent paths and file formats](spec/README.md)
- [Review changes by version](CHANGELOG.md)
