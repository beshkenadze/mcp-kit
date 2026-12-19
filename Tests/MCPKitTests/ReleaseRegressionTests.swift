import Foundation
import Testing
@testable import MCPKit

private func helperLink(_ box: Sandbox) -> URL {
    box.home.appendingPathComponent("Library/Application Support/app.filmcraft/mcp-kit/bin/filmcraft")
}

private func configuration(_ box: Sandbox, agent: AgentID) throws -> URL {
    let definition = try #require(AgentRegistry.load()[agent])
    return MCPEnvironment(home: box.home, bundleURL: box.bundle).expand(definition.config.path)
}

@Test(arguments: [false, true])
func statusDetectsBrokenSharedCommandWithoutRepairingIt(wrongTarget: Bool) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let files = FileManager.default
    let kit = box.kit(desktopInstalled: true)
    let link = helperLink(box)
    let helper = box.integration.helper.resolve(in: box.bundle)
    let agents: [AgentID] = [.codex, .claudeDesktop]
    try files.createDirectory(at: box.home.appendingPathComponent(".codex"), withIntermediateDirectories: true)
    for agent in agents {
        #expect(await kit.status()[agent] == .disconnected)
        try await kit.connect(agent)
    }
    let configs = try agents.map { try configuration(box, agent: $0) }
    let before = try configs.map { try Data(contentsOf: $0) }
    try files.removeItem(at: link)
    let other = box.root.appendingPathComponent("another-cli")
    if wrongTarget {
        try files.copyItem(at: helper, to: other)
        try files.createSymbolicLink(at: link, withDestinationURL: other)
    }

    let broken = await kit.status()
    for agent in agents { #expect(broken[agent] == .outdated) }
    #expect((try? files.destinationOfSymbolicLink(atPath: link.path)) == (wrongTarget ? other.path : nil))
    #expect(try configs.map { try Data(contentsOf: $0) } == before)

    try await kit.reconcile()
    #expect(try files.destinationOfSymbolicLink(atPath: link.path) == helper.path)
    #expect(try configs.map { try Data(contentsOf: $0) } == before)
    for agent in agents { #expect(await kit.status()[agent] == .connected) }
}

@Test(arguments: [false, true])
func statusRequiresAnExecutableBundledHelper(missing: Bool) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let kit = box.kit(desktopInstalled: true)
    try await kit.connect(.claudeDesktop)
    let helper = box.integration.helper.resolve(in: box.bundle)
    if missing {
        try FileManager.default.removeItem(at: helper)
    } else {
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: helper.path)
    }
    guard case .unavailable = await kit.status()[.claudeDesktop] else {
        Issue.record("A broken bundled helper cannot be repaired by changing the link")
        return
    }
    try await kit.disconnect(.claudeDesktop)
    #expect(await kit.status()[.claudeDesktop] == .disconnected)
}

@Test func occupiedHelperPathIsUnavailableAndPreserved() async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let kit = box.kit(desktopInstalled: true)
    try await kit.connect(.claudeDesktop)
    let link = helperLink(box)
    try FileManager.default.removeItem(at: link)
    try box.write("unrelated", to: link)
    guard case .unavailable = await kit.status()[.claudeDesktop] else {
        Issue.record("A regular file must not be reported as a repairable link")
        return
    }
    await #expect(throws: CocoaError.self) { try await kit.reconcile() }
    #expect(try String(contentsOf: link, encoding: .utf8) == "unrelated")
}

@Test(arguments: AgentID.allCases)
func conflictLeavesNoHelperLink(agent: AgentID) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let config = try configuration(box, agent: agent)
    let original = agent == .codex ? "[mcp_servers.filmcraft]\ncommand = '/foreign'\n" : #"{"mcpServers":{"filmcraft":{"command":"/foreign"}}}"#
    try box.write(original, to: config)
    do { try await box.kit(desktopInstalled: true).connect(agent); Issue.record("Expected conflict") }
    catch MCPKitError.conflict(let owner, _) { #expect(owner == agent) }
    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: helperLink(box).path)) == nil)
    #expect(try Data(contentsOf: config) == Data(original.utf8))
}

@Test(arguments: [AgentID.claudeCode, .codex])
func skillConflictLeavesNoRegisteredEntry(agent: AgentID) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    try box.prepareSkills()
    let definition = try #require(AgentRegistry.load()[agent])
    let directory = try #require(definition.skillsDir)
    try FileManager.default.createDirectory(at: try configuration(box, agent: agent).deletingLastPathComponent(), withIntermediateDirectories: true)
    let environment = MCPEnvironment(home: box.home, bundleURL: box.bundle)
    let skill = environment.expand(directory).appendingPathComponent("filmcraft/SKILL.md")
    try box.write("foreign", to: skill)
    let kit = MCPKit(box.skilledIntegration, environment: environment)
    do { try await kit.connect(agent); Issue.record("Expected skill conflict") }
    catch MCPKitError.skillConflict { }
    #expect(!FileManager.default.fileExists(atPath: try configuration(box, agent: agent).path))
    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: helperLink(box).path)) == nil)
    #expect(try String(contentsOf: skill, encoding: .utf8) == "foreign")
}

@Test(arguments: [AgentID.claudeCode, .codex], ["unreadable", "missing helper", "missing skill", "later missing skill", "later skill conflict"])
func preflightFailuresLeaveNoNewResources(agent: AgentID, failure: String) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    try box.prepareSkills()
    let config = try configuration(box, agent: agent)
    try FileManager.default.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
    let definition = try #require(AgentRegistry.load()[agent])
    let environment = MCPEnvironment(home: box.home, bundleURL: box.bundle)
    let skills = environment.expand(try #require(definition.skillsDir))
    var resources = box.skilledIntegration.skills
    switch failure {
    case "unreadable": try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
    case "missing helper": try FileManager.default.removeItem(at: box.bundle.appendingPathComponent("Contents/Helpers/filmcraft-cli"))
    case "missing skill": try FileManager.default.removeItem(at: box.bundle.appendingPathComponent("Skills/filmcraft/SKILL.md"))
    case "later missing skill": resources.append(.bundled("Skills/missing"))
    default:
        resources.append(.bundled("Skills/foreign"))
        try box.write("source", to: box.bundle.appendingPathComponent("Skills/foreign/SKILL.md"))
        try box.write("foreign", to: skills.appendingPathComponent("foreign/SKILL.md"))
    }
    let base = box.integration
    let integration = MCPIntegration(name: base.name, displayName: base.displayName, helper: base.helper, skills: resources)
    let kit = MCPKit(integration, environment: environment)
    await #expect(throws: (any Error).self) { try await kit.connect(agent) }
    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: helperLink(box).path)) == nil)
    #expect(!FileManager.default.fileExists(atPath: skills.appendingPathComponent("filmcraft").path))
    if failure == "unreadable" {
        #expect(try FileManager.default.contentsOfDirectory(atPath: config.path).isEmpty)
    } else { #expect(!FileManager.default.fileExists(atPath: config.path)) }
}

@Test func unsupportedLayoutLeavesNoHelperLink() async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let config = try configuration(box, agent: .codex)
    let original = "mcp_servers.filmcraft.command = '/foreign'\n"
    try box.write(original, to: config)
    do { try await box.kit().connect(.codex, force: true); Issue.record("Expected unsupported layout") }
    catch MCPKitError.unsupportedLayout { }
    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: helperLink(box).path)) == nil)
    #expect(try Data(contentsOf: config) == Data(original.utf8))
}

@Test(arguments: AgentID.allCases)
func forceReplacesForeignEntryCompletely(agent: AgentID) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let config = try configuration(box, agent: agent)
    let original = agent == .codex ? """
    model = 'keep'
    [mcp_servers.other]
    command = '/other'
    [mcp_servers.filmcraft]
    type = 'http'
    url = 'https://x'
    disabled = true
    [mcp_servers.filmcraft.headers]
    A = 'b'
    [mcp_servers.filmcraft.tools.search]
    approval_mode = 'prompt'

    """ : #"{"model":"keep","mcpServers":{"other":{"command":"/other"},"filmcraft":{"type":"http","url":"https://x","headers":{"A":"b"},"disabled":true}}}"#
    try box.write(original, to: config)
    let kit = box.kit(desktopInstalled: true)
    try await kit.connect(agent, force: true)
    #expect(await kit.status()[agent] == .connected)
    let data = try Data(contentsOf: config)
    if agent == .codex {
        let text = String(decoding: data, as: UTF8.self)
        for field in ["type =", "url =", "disabled =", ".headers]", ".tools.search]"] { #expect(!text.contains(field)) }
        #expect(text.contains("model = 'keep'"))
        #expect(text.contains("command = '/other'"))
    } else {
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let servers = try #require(root["mcpServers"] as? [String: [String: Any]])
        let entry = try #require(servers["filmcraft"])
        #expect(Set(entry.keys) == Set(agent == .claudeCode ? ["type", "command", "args", "env"] : ["command", "args", "env"]))
        #expect(root["model"] as? String == "keep")
        #expect(servers["other"]?["command"] as? String == "/other")
    }
}

@Test(arguments: AgentID.allCases, [false, true])
func connectOnCorrectEntryDoesNotRewriteFile(agent: AgentID, existingBackup: Bool) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let config = try configuration(box, agent: agent)
    try box.write(agent == .codex ? "# initial\n" : "{}", to: config)
    let kit = box.kit(desktopInstalled: true)
    try await kit.connect(agent)
    let type = agent == .claudeCode ? #""type":"stdio","# : ""
    let text = agent == .codex ? """
    # preserve formatting
    ratio = 0.1
    precise = 1.0
    [mcp_servers.filmcraft]
    command = '\(helperLink(box).path)'
    args = ['mcp'] # keep
    [mcp_servers.filmcraft.env]
    MODE = 'test'

    """ : """
    {"ratio":0.1,"precise":1.0,"zeta":1,"mcpServers":{"filmcraft":{\(type)"command":"\(helperLink(box).path)","args":["mcp"],"env":{"MODE":"test"}}}}
    """
    try box.write(text, to: config)
    let backup = URL(fileURLWithPath: config.path + ".mcp-kit.bak")
    if existingBackup { try box.write("original backup", to: backup) }
    else { try FileManager.default.removeItem(at: backup) }
    try await kit.connect(agent)
    #expect(try Data(contentsOf: config) == Data(text.utf8))
    if existingBackup { #expect(try String(contentsOf: backup, encoding: .utf8) == "original backup") }
    else { #expect(!FileManager.default.fileExists(atPath: backup.path)) }
}

@Test func reconnectRepairsTheManagedTransportType() async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let config = try configuration(box, agent: .claudeCode)
    try box.write("""
    {"mcpServers":{"filmcraft":{"type":"http","command":"\(helperLink(box).path)","args":["mcp"],"env":{"MODE":"test"}}}}
    """, to: config)
    try await box.kit().connect(.claudeCode)
    let root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: config)) as? [String: Any])
    let entry = try #require((root["mcpServers"] as? [String: [String: Any]])?["filmcraft"])
    #expect(entry["type"] as? String == "stdio")
}

@Test(arguments: ["SKILL.md", "references/guide.md", "references/new.md", "empty directory", "installed content", "old marker", "older version"])
func changedSkillWithSameVersionIsOutdated(change: String) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    try box.prepareSkills()
    let kit = MCPKit(box.skilledIntegration, environment: .init(home: box.home, bundleURL: box.bundle))
    try await kit.connect(.claudeCode)
    let source = box.bundle.appendingPathComponent("Skills/filmcraft")
    let installed = box.home.appendingPathComponent(".claude/skills/filmcraft")
    switch change {
    case "empty directory": try FileManager.default.createDirectory(at: source.appendingPathComponent("empty"), withIntermediateDirectories: true)
    case "installed content": try box.write("tampered", to: installed.appendingPathComponent("references/guide.md"))
    case "older version":
        let marker = installed.appendingPathComponent(".mcp-kit.json")
        var fields = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: marker)) as? [String: String])
        fields["version"] = "0.9"
        try JSONSerialization.data(withJSONObject: fields).write(to: marker)
    case "old marker": try box.write(#"{"bundleID":"app.filmcraft","version":"1.0"}"#, to: installed.appendingPathComponent(".mcp-kit.json"))
    default: try box.write("changed", to: source.appendingPathComponent(change))
    }
    #expect(await kit.status()[.claudeCode] == .outdated)
    try await kit.reconcile()
    #expect(await kit.status()[.claudeCode] == .connected)
    if change == "empty directory" { #expect(FileManager.default.fileExists(atPath: installed.appendingPathComponent("empty").path)) }
    else if change != "old marker" && change != "older version" {
        let file = change == "installed content" ? "references/guide.md" : change
        #expect(try Data(contentsOf: installed.appendingPathComponent(file)) == Data(contentsOf: source.appendingPathComponent(file)))
    }
}

@Test(arguments: AgentID.allCases)
func emptyLegacyCommandDoesNotOwnURLServers(agent: AgentID) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let config = try configuration(box, agent: agent)
    let original = agent == .codex ? "[mcp_servers.filmcraft]\nurl = 'https://x'\n" : #"{"mcpServers":{"filmcraft":{"type":"http","url":"https://x"}}}"#
    try box.write(original, to: config)
    let base = box.integration
    let integration = MCPIntegration(name: base.name, displayName: base.displayName, helper: base.helper,
                                     arguments: base.arguments, env: base.env, legacyCommands: [""])
    let kit = MCPKit(integration, environment: .init(home: box.home, bundleURL: box.bundle, applicationInstalled: { _ in true }))
    #expect(await kit.status()[agent] == .conflict)
    do { try await kit.connect(agent); Issue.record("Expected conflict") }
    catch MCPKitError.conflict { }
    try await kit.disconnect(agent)
    try await kit.reconcile()
    #expect(try Data(contentsOf: config) == Data(original.utf8))
    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: helperLink(box).path)) == nil)
    #expect(!FileManager.default.fileExists(atPath: config.path + ".mcp-kit.bak"))
}

private struct VanishingWriter: ConfigWriter {
    func update(_ url: URL, transform: @Sendable (Data?) throws -> Data, verify: @Sendable (Data?) throws -> Bool) throws {
        try FileManager.default.removeItem(at: url)
        try FileWriter().update(url, transform: transform, verify: verify)
    }
}

@Test(arguments: AgentID.allCases)
func disconnectDoesNotCreateEmptyConfig(agent: AgentID) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    let config = try configuration(box, agent: agent)
    try box.write(agent == .codex ? "# initial\n" : "{}", to: config)
    try await box.kit(desktopInstalled: true).connect(agent)
    let racing = MCPKit(box.integration, environment: .init(home: box.home, bundleURL: box.bundle), writer: VanishingWriter())
    try await racing.disconnect(agent)
    #expect(!FileManager.default.fileExists(atPath: config.path))
    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: helperLink(box).path)) == nil)
}

private struct ChangingBundleWriter: ConfigWriter {
    let bundle: URL

    func update(_ url: URL, transform: @Sendable (Data?) throws -> Data, verify: @Sendable (Data?) throws -> Bool) throws {
        let info = ["CFBundleIdentifier": "app.changed", "CFBundleShortVersionString": "2.0"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: bundle.appendingPathComponent("Contents/Info.plist"))
        try FileWriter().update(url, transform: transform, verify: verify)
    }
}

@Test func connectionUsesOneBundleMetadataSnapshot() async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    try box.prepareSkills()
    let kit = MCPKit(box.skilledIntegration, environment: .init(home: box.home, bundleURL: box.bundle), writer: ChangingBundleWriter(bundle: box.bundle))
    try await kit.connect(.claudeCode)
    let marker = box.home.appendingPathComponent(".claude/skills/filmcraft/.mcp-kit.json")
    let fields = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: marker)) as? [String: String])
    #expect(fields["bundleID"] == "app.filmcraft")
    #expect(fields["version"] == "1.0")
    #expect(await kit.status()[.claudeCode] == .conflict)
}

@Test(arguments: ["reconcile", "disconnectAll"])
func batchOperationsUseOneBundleMetadataSnapshot(operation: String) async throws {
    let box = try Sandbox()
    defer { try? box.cleanup() }
    try box.prepareSkills()
    try FileManager.default.createDirectory(at: box.home.appendingPathComponent(".codex"), withIntermediateDirectories: true)
    let environment = MCPEnvironment(home: box.home, bundleURL: box.bundle)
    let original = MCPKit(box.skilledIntegration, environment: environment)
    for agent: AgentID in [.claudeCode, .codex] { try await original.connect(agent) }
    if operation == "reconcile" {
        for agent: AgentID in [.claudeCode, .codex] {
            let config = try configuration(box, agent: agent)
            let definition = try #require(AgentRegistry.load()[agent])
            let outdated = ServerEntry(command: helperLink(box).path, args: ["old"], env: [:], type: definition.entry.type)
            try ConfigReader.updating(Data(contentsOf: config), definition: definition, name: "filmcraft", entry: outdated).write(to: config)
        }
    }
    let kit = MCPKit(box.skilledIntegration, environment: environment, writer: ChangingBundleWriter(bundle: box.bundle))
    if operation == "reconcile" { try await kit.reconcile() }
    else { try await kit.disconnectAll() }
    for agent: AgentID in [.claudeCode, .codex] {
        let config = try configuration(box, agent: agent)
        let definition = try #require(AgentRegistry.load()[agent])
        let entry = try ConfigReader.entry(in: Data(contentsOf: config), definition: definition, name: "filmcraft")
        if operation == "reconcile" {
            #expect(entry?.command == helperLink(box).path)
            #expect(entry?.args == box.integration.arguments)
        } else { #expect(entry == nil) }
    }
}
