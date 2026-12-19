import SwiftUI
import MCPKit

@MainActor
final class Studio: ObservableObject {
    @Published var frame = 120
    @Published var format = "png"
    @Published private(set) var image: NSImage?
    @Published private(set) var caption = "Waiting for the helper"
    @Published private(set) var rendering = false
    @Published private(set) var installed = false
    @Published private(set) var busy = false
    @Published private(set) var statuses: [AgentID: AgentStatus] = [:]
    @Published private(set) var message: String?

    private let practice: Practice
    private let live = MCPKit(FilmCraft.integration)
    private var kit: MCPKit { installed ? live : practice.kit }

    init(practice: Practice) { self.practice = practice }

    func render() async {
        guard !rendering else { return }
        rendering = true
        defer { rendering = false }
        let number = frame
        let type = format
        do {
            let bytes = try await Preview.render(helper: FilmCraft.helper, frame: number, format: type)
            guard let preview = NSImage(data: bytes) else { throw DemoError("Cannot decode the frame.") }
            image = preview
            caption = "Frame \(number)  ·  960 × 540  ·  \(type.uppercased())"
        } catch {
            image = nil
            caption = error.localizedDescription
        }
    }

    enum Action {
        case refresh, switchMode, removeLink, repair, connect(AgentID), disconnect(AgentID)

        var title: String {
            switch self {
            case .connect(let agent): "Connect \(agent.title)"
            case .disconnect(let agent): "Disconnect \(agent.title)"
            case .repair: "Repair connections"
            case .refresh: "Refresh"
            case .switchMode: "Switch mode"
            case .removeLink: "Remove test link"
            }
        }
    }

    func perform(_ action: Action) async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            switch action {
            case .refresh: break
            case .switchMode:
                statuses = [:]
                installed.toggle()
            case .removeLink:
                guard !installed else { return }
                try practice.removeTestLink()
            case .repair:
                try await kit.reconcile()
            case .connect(let agent):
                let receipt = try await kit.connect(agent)
                if installed { message = receipt.restartHint ?? "Restart \(agent.title) to load FilmCraft." }
            case .disconnect(let agent):
                try await kit.disconnect(agent)
                if installed { message = "Restart \(agent.title) to stop the helper." }
            }
        } catch MCPKitError.skillConflict(let url) {
            message = "Another skill uses \(url.path). FilmCraft left it unchanged."
        } catch MCPKitError.conflict(let agent, _) {
            message = "Another server uses filmcraft in \(agent.title)."
        } catch {
            message = error.localizedDescription
        }
        statuses = await kit.status()
    }
}
