# FilmCraft

FilmCraft shows how to give an agent a tool from your macOS app.
The user clicks **Connect** in FilmCraft. After a restart, the agent can render a frame even when FilmCraft is closed.

The [app](App/Connections.swift) declares the command once.
MCPKit writes the correct settings for each agent and repairs the shared command if the app moves.
To see this without changing your settings, [test a broken link](#test-a-broken-link) in Practice.

The [helper](../../Sources/ExampleHelper/ExampleHelper.swift) serves three tools for a 10-second clip at 24 frames per second.

| Tool | Example arguments | Result |
| --- | --- | --- |
| `ping` | `{}` | The text `pong`. |
| `clip_info` | `{}` | The object `{"frames":240,"fps":24}` and a short description. |
| `render_frame` | `{"frame":120,"format":"jpeg"}` | A 960 × 540 image. The default format is PNG. |

The helper generates each frame in memory. It does not read media files.
An agent can use the helper while the FilmCraft window is closed.

## Build the app

Use a Mac with macOS 15 or later and Swift 6.2.3 or later.
Run all commands in this guide from the repository root.

```sh
./Examples/FilmCraft/build.sh
open .build/demo/FilmCraft.app
```

The [build script](build.sh) compiles two executables. It copies the helper, the agent registry and the skill into the app.
It signs the helper and the app for local use. For distribution, follow the [signing procedure](../../docs/integration.md#sign-the-app).

## Preview a frame

1. Select **Practice**.
2. Set **Frame** to **120**.
3. Select **JPEG**.
4. Click **Render**.
5. Check the caption for `Frame 120` and `JPEG`.

The [preview client](App/Preview.swift) starts `Contents/Helpers/filmcraft-cli` directly.
It sends a `tools/call` request through a pipe. The client decodes the image in the response.
You can render frames without an agent connection.

## Test a broken link

Practice uses a temporary home directory. FilmCraft creates test settings for three agents in that directory.
It deletes the directory when you quit the app normally.

1. Click **Connect** beside Codex.
2. Click **Connect** beside Claude Desktop.
3. Click **Remove test link**. FilmCraft removes the shared link and keeps both configuration files.
4. Check that both agents show **Needs repair**.
5. Click **Repair** beside either agent.
6. Check that both agents show **Connected**. Claude Code must stay disconnected.

This procedure reproduces [issue #1](https://github.com/beshkenadze/mcp-kit/issues/1).
The [registration code](App/Connections.swift) uses an injected `MCPEnvironment`.
The [controls](App/Studio.swift) call the same library methods in both modes.

## Connect an installed agent

**Important** — An installed agent uses your actual configuration files.
FilmCraft can also install its [skill](Skills/filmcraft/SKILL.md) for Claude Code and Codex.

1. Copy `.build/demo/FilmCraft.app` to a permanent location before you connect an agent.
2. Start that copy.
3. Select **Installed agents**.
4. Click **Connect** beside one agent.
5. Check the agent name in the dialog.
6. Confirm the change.
7. Restart the agent.
8. Send this request to the agent.

> Use FilmCraft to render frame 120 of Alpine Lake as a PNG. Show the image.

If the agent needs approval to call a tool, review the request.
The agent must support image results to display the frame.
To check a text response, ask the agent to call `clip_info`.

If FilmCraft shows **Name conflict**, another entry uses `filmcraft`.
FilmCraft leaves that entry unchanged. See [connection states](../../docs/integration.md#check-the-connection).

## Remove a connection

1. Select **Installed agents**.
2. Click **Disconnect** beside each agent that you connected.
3. Confirm each change.
4. Restart each agent.
5. Delete the app only after you disconnect the agents.

Switching to Practice does not remove installed connections.

## Check the app without a window

Run this command after the build.

```sh
.build/demo/FilmCraft.app/Contents/MacOS/FilmCraft --check
```

The [check](App/Check.swift) uses temporary files. It starts the helper through the same link that an agent uses.
It checks both image formats and the error for frame 240. A successful check prints these lines.

```text
Agents: 3 connected after repair
Tools: ping, clip_info, render_frame
Frames: 0, 120, 239 (960 x 540)
Agents: 3 disconnected
```

For the library tests, run `swift test`. See [test isolation](../../spec/README.md#test-isolation) before you enable live tests.
