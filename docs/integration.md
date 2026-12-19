# Connect a macOS app to an agent

[FilmCraft](../Examples/FilmCraft/README.md) has two executables.
The app manages agent settings. The helper serves tool calls through standard input and output (stdio).
Each agent starts its own helper process.

Use macOS 15 or later and Swift 6.2.3 or later.
The app needs access to agent files outside its bundle. Run the app without App Sandbox.

## Add the package

1. Add the [MCPKit package](https://github.com/beshkenadze/mcp-kit.git) to your Xcode project.
2. Select version 1.0.1 or a later 1.x release.
3. Add the `MCPKit` product to the app target.
4. Create a macOS command-line target for the helper.
5. Add the `MCPKitServer` product to the helper target.
6. Implement the [tools](tools.md).

MCPKitServer includes the Swift SDK for MCP as a dependency.
Remove any direct SDK dependency if your code uses only MCPKit and MCPKitServer.
If you also use the SDK directly, select a compatible 1.x version.

FilmCraft uses both products in its app target.
Its [preview](../Examples/FilmCraft/App/Preview.swift) uses the SDK client to call the helper.
You can omit that client if only external agents call your tools.

## Embed the helper

1. Name the helper executable `filmcraft-cli`.
2. Open **Build Phases** in the app target.
3. Add the helper target to **Target Dependencies**.
4. Add a **Copy Files** phase.
5. Set **Destination** to **Wrapper**.
6. Set **Subpath** to `Contents/Helpers`.
7. Add the helper executable from **Products**.
8. Select **Code Sign On Copy**.
9. Copy the optional skill folder to `Contents/Resources/Skills/filmcraft`. Preserve the directory structure.

Set `CFBundleIdentifier` and `CFBundleShortVersionString` in the app's `Contents/Info.plist`.
The [demo script](../Examples/FilmCraft/build.sh) builds the same layout with SwiftPM.
It also copies the SwiftPM resource bundle that contains the agent registry.

```text
FilmCraft.app/
└── Contents/
    ├── Info.plist
    ├── MacOS/FilmCraft
    ├── Helpers/filmcraft-cli
    └── Resources/
        ├── MCPKit_MCPKit.bundle/
        └── Skills/filmcraft/SKILL.md
```

## Register the helper

Use paths relative to the app bundle. The [FilmCraft declaration](../Examples/FilmCraft/App/Connections.swift) uses these paths.

```swift
import MCPKit

let integration = MCPIntegration(
    name: "filmcraft",
    displayName: "FilmCraft",
    helper: .bundled("Contents/Helpers/filmcraft-cli"),
    skills: [.bundled("Contents/Resources/Skills/filmcraft")]
)
let kit = MCPKit(integration)
```

Use a unique `name` for the agent entry. Omit `skills` if you have no skill.
Use `arguments` for command arguments and `env` for environment variables.
FilmCraft needs neither. Its helper starts the server immediately.

If the app executable also serves MCP, use `.bundled("Contents/MacOS/YourApp")` and `arguments: ["--mcp"]`.
Handle that argument before you start the interface or load the app model.
Keep all diagnostics on standard error.

### Respond to user actions

Keep one `MCPKit` instance for the integration. Call these methods from asynchronous code.
Each row describes a separate action.

| When | Call | Result |
| --- | --- | --- |
| The app starts | `try await kit.reconcile()` | Repair existing connections. Leave disconnected agents alone. |
| The user opens settings | `let statuses = await kit.status()` | Read the status of each agent. Leave files unchanged. |
| The user selects Connect | `let result = try await kit.connect(.codex)` | Register the helper and install applicable skills. |
| The user selects Disconnect | `try await kit.disconnect(.codex)` | Remove the entry and any resources that other agents no longer need. |
| The user removes the app | `try await kit.disconnectAll()` | Remove the connections before the app disappears. |

Show `result.restartHint` when it contains a message. Refresh the status after each change.
MCPKit does not monitor files, restart agents or provide a user interface.
See [Studio.swift](../Examples/FilmCraft/App/Studio.swift) for an example.

## Check the connection

MCPKit checks the configuration, the helper and the skills. It does not start the agent.
Use a tool call such as `ping` to check the running server.

| Status | Meaning | Action |
| --- | --- | --- |
| `.agentNotFound` | No detection rule matched. | Check the [agent paths](../spec/README.md). |
| `.disconnected` | The agent has no entry for this name. | Offer **Connect**. |
| `.connected` | The entry, link, executable and applicable skills match. | Restart the agent if it still uses old settings. |
| `.outdated` | The entry, link or skill needs repair. | Call `reconcile()`. |
| `.conflict` | A different command or an entry without a command uses the name. | Review the entry with the user. |
| `.unavailable(reason)` | MCPKit cannot use the helper, configuration or skill. | Show the reason. Check the bundle and permissions. |

### Repair a missing command

The app registers the same symbolic link for all agents.
For FilmCraft the link is `~/Library/Application Support/app.filmcraft.demo/mcp-kit/bin/filmcraft`.
It points to the helper in the current app bundle.
If the helper needs its own location, resolve the link with `realpath`.

A missing link or a link to another executable gives `.outdated` for each owned entry.
A missing or non-executable helper gives `.unavailable`. A regular file at the link path also blocks repair.
[Try the repair in Practice](../Examples/FilmCraft/README.md#test-a-broken-link).

`reconcile()` updates the link only if a link or an owned entry exists.
It attempts all outdated connections before it throws the first connection error.
If an operation stops after a partial change, correct the cause and retry.

### Adopt a previous command

MCPKit owns an entry if its command matches the stable path or an explicit previous path.
If an earlier version registered the app executable directly, declare its exact path.

```swift
let integration = MCPIntegration(
    name: "filmcraft",
    displayName: "FilmCraft",
    helper: .bundled("Contents/Helpers/filmcraft-cli"),
    legacyCommands: ["/Applications/FilmCraft.app/Contents/MacOS/FilmCraft"]
)
```

Declare only commands that your previous installer wrote. The default list is empty.
MCPKit ignores empty strings. It does not normalize paths, resolve links or match filenames for this comparison.
Arguments and environment variables do not determine ownership.

An entry with a previous command gives `.outdated`.
Both `connect()` and `reconcile()` can adopt it without force.
`disconnect()` can remove it. MCPKit checks ownership again before it writes the change.

**Important** — `connect(.codex, force: true)` replaces the entire conflicting entry, including custom settings.
Ask the user before you use this option. FilmCraft never forces a connection.
Force does not replace a skill folder that belongs to another app or has no ownership marker.

## Manage skills and configuration files

MCPKit installs a copy of the skill for Claude Code and Codex.
Claude Desktop manages skills in the cloud. See the [registry](../spec/README.md) for all paths.

The `.mcp-kit.json` marker contains the bundle ID, app version and a SHA-256 digest.
MCPKit checks the contents of the source and installed directories, including supporting files.
A missing skill, an older marker without a digest or a changed file requires repair.
A conflicting marker gives `.unavailable`. A connection attempt throws `skillConflict`.

MCPKit resolves shared skill directories through symbolic links.
It retains a shared skill while another agent uses it.
If MCPKit cannot read another agent's configuration, it retains the helper link and any skills that agent might use.

The default `FileWriter` follows a configuration symlink and preserves the link.
It reads the latest file before it applies the change.
It preserves unrelated JSON values, TOML text and additional fields of owned entries.
See the [file formats](../spec/README.md) for the limits of TOML support.

1. If the current file already matches, the writer skips the write and the backup.
2. Before it changes an existing file, the writer saves the previous contents as `<target>.mcp-kit.bak`.
3. The writer creates a temporary file beside the target. It preserves permissions or uses `0600` for a new file.
4. The writer renames the temporary file and checks the result.
5. If the check fails, the writer retries once with the latest contents.

The writer leaves unreadable files unchanged. Disconnect does not recreate a missing file.
MCPKit has no lock across processes and no rollback.
If you supply a custom `ConfigWriter`, implement these steps in its synchronous `update` method.

## Sign the app

The demo uses a local signature. For a Developer ID build, use the same signing team for both targets.

1. Enable **Hardened Runtime** for the app and the helper.
2. Sign the helper before you sign the app.
3. Sign the app with the same identity and runtime option.
4. Check the signature of the app.
5. Check the runtime flag of the helper.

For a manual build, replace the example identity with your own.

```sh
identity="Developer ID Application: Your Team (TEAMID)"
helper="FilmCraft.app/Contents/Helpers/filmcraft-cli"
codesign --force --options runtime --timestamp --sign "$identity" "$helper"
codesign --force --options runtime --timestamp --sign "$identity" FilmCraft.app
codesign --verify --deep --strict FilmCraft.app
codesign -d --verbose=4 "$helper"
```
