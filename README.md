# MCPKit

[![CI](https://github.com/beshkenadze/mcp-kit/actions/workflows/ci.yml/badge.svg)](https://github.com/beshkenadze/mcp-kit/actions/workflows/ci.yml)

Give Claude Code, Claude Desktop and Codex access to tools in your macOS app.

Your app registers a command-line helper with each agent you select.
The agent starts the helper and sends requests through standard input and output (stdio).
The helper runs a local Model Context Protocol (MCP) server. It needs no HTTP port.

## Try FilmCraft

[FilmCraft](Examples/FilmCraft/README.md) shows how a SwiftUI app and an agent can use the same helper.
Choose a frame of Alpine Lake. The helper draws the frame and returns a PNG or JPEG image.

![FilmCraft shows a frame of Alpine Lake and three practice agents.](docs/filmcraft.png)

Use macOS 15 or later and Swift 6.2.3 or later. Run these commands from the repository root.

```sh
./Examples/FilmCraft/build.sh
open .build/demo/FilmCraft.app
```

1. Keep **Practice** selected. This mode uses temporary files.
2. Select frame **120**.
3. Click **Render**. Check the frame number below the image.
4. Click **Connect** beside Codex.
5. Click **Remove test link**. The Codex status changes to **Needs repair**.
6. Click **Repair**. The status changes to **Connected**.

Practice works without an installed agent. To use an installed agent, follow the [connection procedure](Examples/FilmCraft/README.md#connect-an-installed-agent).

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
