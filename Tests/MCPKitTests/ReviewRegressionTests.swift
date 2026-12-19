import Foundation
import Testing
@testable import MCPKit

private func helperLink(_ box: Sandbox) -> URL {
    box.home.appendingPathComponent("Library/Application Support/app.filmcraft/mcp-kit/bin/filmcraft")
}

@Test func connectDisconnectCyclesRestoreTheOriginalFile() async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let kit = box.kit()
    let config = box.home.appendingPathComponent(".codex/config.toml")
    let original = "model = \"x\"\n\n[history]\nmax_bytes = 42\n"
    try box.write(original, to: config)
    for _ in 0..<3 {
        try await kit.connect(.codex)
        try await kit.disconnect(.codex)
    }
    #expect(try String(contentsOf: config, encoding: .utf8) == original)
}

@Test(arguments: ["", "\n", "\n\n", "\n\n\n"])
func connectDisconnectNormalizesTrailingNewlines(ending: String) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let kit = box.kit()
    let config = box.home.appendingPathComponent(".codex/config.toml")
    let body = "model = \"x\"\n\n[history]\nmax_bytes = 42"
    try box.write(body + ending, to: config)
    for _ in 0..<3 {
        try await kit.connect(.codex)
        try await kit.disconnect(.codex)
    }
    #expect(try Data(contentsOf: config) == Data((body + "\n").utf8))
}

@Test func disconnectPreservesChangesMadeAfterConnection() async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let config = box.home.appendingPathComponent(".codex/config.toml")
    let original = "[history]\nmax_bytes = 42\n"
    try box.write(original, to: config)
    let kit = box.kit()
    try await kit.connect(.codex)
    let connected = try String(contentsOf: config, encoding: .utf8)
    try box.write(connected.replacingOccurrences(of: "max_bytes = 42", with: "max_bytes = 99"), to: config)
    try await kit.disconnect(.codex)
    #expect(try String(contentsOf: config, encoding: .utf8) == "[history]\nmax_bytes = 99\n")
}

@Test func disconnectRemovesAnOwnedTableBetweenOtherTablesWithoutExtraBlankLines() async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let config = box.home.appendingPathComponent(".codex/config.toml")
    let owned = "[mcp_servers.filmcraft]\ncommand = \"\(helperLink(box).path)\"\nargs = [\"mcp\"]\n\n[mcp_servers.filmcraft.env]\nMODE = \"test\"\n"
    try box.write("[a]\nx = 1\n\n" + owned + "\n[b]\ny = 2\n", to: config)
    try await box.kit().disconnect(.codex)
    #expect(try String(contentsOf: config, encoding: .utf8) == "[a]\nx = 1\n\n[b]\ny = 2\n")
}

@Test(arguments: AgentID.allCases)
func connectingAnUndetectedAgentReportsFailure(agent: AgentID) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    do { try await box.kit().connect(agent); Issue.record("Expected agentNotFound") }
    catch MCPKitError.agentNotFound(let missing) { #expect(missing == agent) }
    #expect(!FileManager.default.fileExists(atPath: helperLink(box).path))
}

@Test(arguments: [false, true])
func reconcileDoesNothingBeforeTheFirstConnection(helperMissing: Bool) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    try FileManager.default.createDirectory(at: box.home.appendingPathComponent(".codex"), withIntermediateDirectories: true)
    if helperMissing { try FileManager.default.removeItem(at: box.bundle.appendingPathComponent("Contents/Helpers/filmcraft-cli")) }
    try await box.kit().reconcile()
    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: helperLink(box).path)) == nil)
    #expect(!FileManager.default.fileExists(atPath: box.home.appendingPathComponent(".codex/config.toml").path))
}

@Test func reconcileRepointsAnExistingDanglingLinkWithoutConnectingAgents() async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let link = helperLink(box)
    try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: box.root.appendingPathComponent("Deleted.app/helper"))
    try await box.kit().reconcile()
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == box.bundle.appendingPathComponent("Contents/Helpers/filmcraft-cli").path)
    #expect(await box.kit().status()[.codex] == .agentNotFound)
}

@Test func reconcileRestoresAMissingHelperLinkForAnOwnedEntry() async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let config = box.home.appendingPathComponent(".codex/config.toml")
    try box.write(String(decoding: fixture(.codex, "missing", "after", home: box.home, ext: "toml"), as: UTF8.self), to: config)
    let kit = box.kit()
    #expect(await kit.status()[.codex] == .outdated)
    try await kit.reconcile()
    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: helperLink(box).path)) != nil)
    #expect(await kit.status()[.codex] == .connected)
}

@Test(arguments: [AgentID.codex, .claudeCode])
func symlinkedConfigsKeepTheirLinksAndWriteBesideTheTarget(agent: AgentID) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let definition = try #require(AgentRegistry.load()[agent])
    let config = MCPEnvironment(home: box.home, bundleURL: box.bundle).expand(definition.config.path)
    let real = box.root.appendingPathComponent("dotfiles/config")
    let before = agent == .codex ? "model = \"x\"\n" : "{\"theme\":\"dark\"}"
    try box.write(before, to: real)
    try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: real.path)
    try FileManager.default.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
    let intermediate = box.root.appendingPathComponent("config-link")
    try FileManager.default.createSymbolicLink(atPath: intermediate.path, withDestinationPath: "dotfiles/config")
    try FileManager.default.createSymbolicLink(at: config, withDestinationURL: intermediate)
    let kit = box.kit()
    try await kit.connect(agent)
    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: config.path)) != nil)
    #expect(await kit.status()[agent] == .connected)
    #expect(try String(contentsOf: real, encoding: .utf8).contains("filmcraft"))
    #expect(try String(contentsOfFile: real.path + ".mcp-kit.bak", encoding: .utf8) == before)
    #expect(!FileManager.default.fileExists(atPath: config.path + ".mcp-kit.bak"))
    #expect(try FileManager.default.attributesOfItem(atPath: real.path)[.posixPermissions] as? Int == 0o640)
    try await kit.disconnect(agent)
    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: config.path)) != nil)
    #expect(!String(decoding: try Data(contentsOf: real), as: UTF8.self).contains("filmcraft"))
}

@Test(arguments: [false, true])
func commentsAndBlankLinesBeforeTheNextTableSurvive(disconnect: Bool) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let config = box.home.appendingPathComponent(".codex/config.toml")
    let suffix = "\n# history settings\n\n[history]\nmax_bytes = 42\n"
    try box.write("[mcp_servers.filmcraft]\ncommand = \"\(helperLink(box).path)\"\nargs = [\"old\"] # owned line\n" + suffix, to: config)
    if disconnect { try await box.kit().disconnect(.codex) }
    else { try await box.kit().connect(.codex) }
    let text = try String(contentsOf: config, encoding: .utf8)
    #expect(text.hasSuffix(suffix))
    if disconnect { #expect(!text.contains("# owned line")) }
}

@Test(arguments: [AgentID.claudeDesktop, .claudeCode])
func unreadableOtherConfigsDoNotBlockDisconnectAndRetainPossibleSharedResources(other: AgentID) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    try box.prepareSkills()
    let shared = box.home.appendingPathComponent(".agents/skills")
    try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: box.home.appendingPathComponent(".claude/skills"), withDestinationURL: shared)
    try FileManager.default.createDirectory(at: box.home.appendingPathComponent(".codex"), withIntermediateDirectories: true)
    let kit = MCPKit(box.skilledIntegration, environment: .init(home: box.home, bundleURL: box.bundle, applicationInstalled: { _ in true }))
    try await kit.connect(.codex)
    let definition = try #require(AgentRegistry.load()[other])
    let broken = MCPEnvironment(home: box.home, bundleURL: box.bundle).expand(definition.config.path)
    try box.write("{ broken", to: broken)
    try await kit.disconnect(.codex)
    #expect(await kit.status()[.codex] == .disconnected)
    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: helperLink(box).path)) != nil)
    #expect(FileManager.default.fileExists(atPath: shared.appendingPathComponent("filmcraft").path) == (other == .claudeCode))
    #expect(try String(contentsOf: broken, encoding: .utf8) == "{ broken")
}

@Test func reconcileRepairsRemainingOutdatedAgentsBeforeThrowingTheFirstFailure() async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    try box.prepareSkills()
    try box.write("{\"mcpServers\":{\"filmcraft\":{\"command\":\"\(helperLink(box).path)\",\"args\":[\"old\"]}}}", to: box.home.appendingPathComponent(".claude.json"))
    try box.write("[mcp_servers.filmcraft]\ncommand = \"\(helperLink(box).path)\"\nargs = [\"old\"]\n", to: box.home.appendingPathComponent(".codex/config.toml"))
    let conflict = box.home.appendingPathComponent(".claude/skills/filmcraft")
    try box.write("user skill", to: conflict.appendingPathComponent("SKILL.md"))
    let kit = MCPKit(box.skilledIntegration, environment: .init(home: box.home, bundleURL: box.bundle))
    #expect(await kit.status()[.claudeCode] == .outdated)
    #expect(await kit.status()[.codex] == .outdated)
    do { try await kit.reconcile(); Issue.record("Expected the first agent's skill conflict") }
    catch MCPKitError.skillConflict(let url) { #expect(url.path == conflict.resolvingSymlinksInPath().path) }
    #expect(await kit.status()[.codex] == .connected)
    #expect(try String(contentsOf: conflict.appendingPathComponent("SKILL.md"), encoding: .utf8) == "user skill")
}

@Test(arguments: [false, true])
func userTOMLFieldsAndToolSubtablesSurviveOwnedFieldUpdates(reconcile: Bool) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let config = box.home.appendingPathComponent(".codex/config.toml")
    let controls = "enabled = false\ntool_timeout_sec = 300\ndefault_tools_approval_mode = 'approve'\nenabled_tools = [\"search\"] # user selection\n"
    let tool = "[mcp_servers.filmcraft.tools.search]\napproval_mode = 'prompt'\noutput_token_limit = 30000\n"
    let history = "\n# history settings\n[history]\nmax_bytes = 42\n"
    try box.write("[mcp_servers.filmcraft]\ncommand = \"\(helperLink(box).path)\"\nargs = [\"old\"] # arguments\n" + controls + "\n# tool policies\n" + tool + history + "\n[mcp_servers.filmcraft.env]\nMODE = 'old'\nOBSOLETE = 'remove'\n", to: config)
    let kit = box.kit()
    if reconcile { try await kit.reconcile() }
    else { try await kit.connect(.codex) }
    let text = try String(contentsOf: config, encoding: .utf8)
    #expect(text.contains(controls))
    #expect(text.contains("\n# tool policies\n" + tool))
    #expect(text.contains(history))
    #expect(text.contains("args = [\"mcp\"] # arguments"))
    #expect(!text.contains("OBSOLETE"))
    #expect(await kit.status()[.codex] == .connected)
}

@Test(arguments: [AgentID.claudeCode, .claudeDesktop])
func userJSONFieldsSurviveAnOutdatedRewrite(agent: AgentID) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let definition = try #require(AgentRegistry.load()[agent])
    let config = MCPEnvironment(home: box.home, bundleURL: box.bundle).expand(definition.config.path)
    try box.write("{\"mcpServers\":{\"filmcraft\":{\"command\":\"\(helperLink(box).path)\",\"args\":[\"old\"],\"enabled\":false,\"preferences\":{\"allow\":[\"read\"]}}}}", to: config)
    let kit = box.kit(desktopInstalled: true)
    try await kit.reconcile()
    let root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: config)) as? [String: Any])
    let entry = try #require((root["mcpServers"] as? [String: [String: Any]])?["filmcraft"])
    #expect(entry["enabled"] as? Bool == false)
    #expect(entry["preferences"] as? NSDictionary == ["allow": ["read"]] as NSDictionary)
    #expect(await kit.status()[agent] == .connected)
}
