# Agent files and test fixtures

[agents.json](agents.json) defines how MCPKit detects agents and writes their settings.
SwiftPM copies this file into the MCPKit resource bundle.
MCPKit reads the same registry in the app and in tests.

## Find the agent files

In this guide, `~` means the home directory in `MCPEnvironment`.
The [FilmCraft demo](../Examples/FilmCraft/README.md) uses a temporary directory in Practice.
In **Installed agents**, it uses your home directory.

| Agent | Detection rule | Configuration file | Skill directory |
| --- | --- | --- | --- |
| Claude Code | Either `~/.claude.json` or `~/.claude` exists. | `~/.claude.json` | `~/.claude/skills` |
| Claude Desktop | Launch Services finds `com.anthropic.claudefordesktop`. | `~/Library/Application Support/Claude/claude_desktop_config.json` | None. Desktop manages skills in the cloud. |
| Codex | `~/.codex` exists. | `~/.codex/config.toml` | `~/.agents/skills` |

An injected environment reports no installed desktop app unless you supply `applicationInstalled`.
The live environment uses Launch Services. MCPKit does not run an agent CLI to detect it.

## Read the entries

FilmCraft uses the server name `filmcraft`.
The examples use the home directory `/Users/demo`. MCPKit writes the actual absolute path on your Mac.

### Claude Code

MCPKit writes the entry under the top-level `mcpServers` key.
It leaves project entries under `projects` unchanged.

```json
{
  "mcpServers": {
    "filmcraft": {
      "type": "stdio",
      "command": "/Users/demo/Library/Application Support/app.filmcraft.demo/mcp-kit/bin/filmcraft",
      "args": [],
      "env": {}
    }
  }
}
```

### Claude Desktop

MCPKit uses the same JSON structure but omits the optional `type` key.
Desktop also accepts `"type": "stdio"`.
Restart Claude Desktop after you change its configuration.

### Codex

MCPKit writes a TOML table for the command.
If you specify environment variables, MCPKit writes their string values under `[mcp_servers.filmcraft.env]`.
FilmCraft has no environment variables.

```toml
[mcp_servers.filmcraft]
command = "/Users/demo/Library/Application Support/app.filmcraft.demo/mcp-kit/bin/filmcraft"
args = []
```

MCPKit manages `command`, `args`, `env` and the transport type where the registry specifies one.
It preserves other fields and subtables on owned entries.
The TOML reader supports explicit stdio tables.
An inline table or a dotted key for a managed field can cause `unsupportedLayout`.
MCPKit leaves unreadable configurations unchanged. See [ownership and repair](../docs/integration.md#check-the-connection).

## Test isolation

Run `swift test` from the repository root.
The registration tests use temporary directories. The server tests use an SDK client and `InMemoryTransport`.
The [FilmCraft check](../Examples/FilmCraft/README.md#check-the-app-without-a-window) also tests the packaged executable over stdio.

**Important** — The optional live test writes to your actual Claude Code and Codex files.
Use it only if you intend to change those files. Install both agent CLIs first.

```sh
swift build
MCPKIT_LIVE=1 swift test --filter liveSmokeRegistersAHelperAndChecksAgentCLIs
```

The [live test](../Tests/MCPKitTests/LiveSmokeTests.swift) registers a unique server name without skills.
It checks the connection with `claude mcp get` and the command with `codex mcp get`.
It attempts to disconnect both agents after the test, including on failure.

## Compare the fixtures

Each [fixture](fixtures) has a `before` directory and an `after` directory.
The path format is `fixtures/<agent>/<case>/{before,after}`.
A `.absent` file indicates that no configuration exists.
The tests substitute a temporary home directory for `$HOME`.

The fixtures use a different app bundle from the interactive demo.

| Field | Fixture value |
| --- | --- |
| Name | `filmcraft` |
| Bundle ID | `app.filmcraft` |
| Arguments | `["mcp"]` |
| Environment | `{"MODE":"test"}` |

Tests compare JSON values and exact TOML bytes.
Conflict cases and invalid files must retain the original input.
Only the Codex fixtures test TOML comments.

## Registry sources

The project checked these references on 7 November 2026.
It also checked the bundle ID in Claude Desktop 4.16336.0 without reading user settings.

- [Claude Code configuration scopes](https://code.claude.com/docs/en/mcp#mcp-installation-scopes)
- [Claude Code and Desktop examples](https://code.claude.com/docs/en/mcp#use-claude-code-as-an-mcp-server)
- [Claude Code skills](https://code.claude.com/docs/en/skills#choose-where-skills-load)
- [Local MCP servers in Claude Desktop](https://modelcontextprotocol.io/docs/develop/connect-local-servers)
- [Claude Desktop download](https://claude.ai/download)
- [Codex MCP settings](https://learn.chatgpt.com/docs/extend/mcp?surface=cli)
- [Codex skills](https://learn.chatgpt.com/docs/build-skills#where-codex-loads-local-skills)
