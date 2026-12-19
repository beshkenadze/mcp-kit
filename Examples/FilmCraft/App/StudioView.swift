import SwiftUI
import MCPKit

struct StudioView: View {
    @ObservedObject var studio: Studio
    @State private var pending: Studio.Action?

    private let accent = Color(red: 1, green: 0.66, blue: 0.39)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "film.stack.fill").font(.title2).foregroundStyle(accent)
                Text("FilmCraft").font(.system(size: 19, weight: .semibold))
                Divider().frame(height: 17).padding(.horizontal, 4)
                Text("MCPKit demo").foregroundStyle(.secondary)
                Spacer()
                Label("Local · stdio", systemImage: "terminal").font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24).frame(height: 62)
            Divider()
            HStack(alignment: .top, spacing: 0) {
                preview.padding(24)
                Divider()
                connections.padding(22).frame(width: 316)
            }
        }
        .background(Color(red: 0.105, green: 0.11, blue: 0.135))
        .frame(width: 952, height: 562)
        .tint(accent)
        .preferredColorScheme(.dark)
        .alert(pending?.title ?? "", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), presenting: pending) { action in
            Button("Cancel", role: .cancel) {}
            Button(action.title) { Task { await studio.perform(action) } }
        } message: { _ in
            Text("FilmCraft will change the agent configuration on this Mac. It can also install or remove the FilmCraft skill.")
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Alpine Lake").font(.title2.bold())
                Spacer()
                Text("240 FRAMES   /   24 FPS").font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
            }
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.35))
                if let image = studio.image {
                    Image(nsImage: image).resizable().scaledToFit()
                }
                if studio.rendering { ProgressView().controlSize(.small) }
            }
            .aspectRatio(16.0 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityLabel("Alpine Lake. " + studio.caption)
            HStack {
                Text("Frame").foregroundStyle(.secondary)
                Slider(value: Binding(get: { Double(studio.frame) }, set: { studio.frame = Int($0.rounded()) }),
                       in: 0...239) { Text("Frame") }.labelsHidden()
                Text(String(format: "%03d", studio.frame)).monospacedDigit()
                Stepper("Frame", value: $studio.frame, in: 0...239).labelsHidden()
                Picker("Format", selection: $studio.format) {
                    Text("PNG").tag("png")
                    Text("JPEG").tag("jpeg")
                }.labelsHidden().frame(width: 78)
                Button("Render") { Task { await studio.render() } }
                    .keyboardShortcut(.return, modifiers: [])
                    .buttonStyle(.borderedProminent)
            }.disabled(studio.rendering)
            HStack {
                Text("render_frame").foregroundStyle(accent)
                Spacer()
                Text(studio.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            .font(.system(.callout, design: .monospaced))
            Spacer(minLength: 0)
        }
    }

    private var connections: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("Agents").font(.title2.bold())
                Spacer()
                Button { perform(.refresh) } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.plain).help("Refresh status").accessibilityLabel("Refresh status")
            }
            Picker("Configuration", selection: Binding(
                get: { studio.installed }, set: { if $0 != studio.installed { perform(.switchMode) } }
            )) {
                Text("Practice").tag(false)
                Text("Installed agents").tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            Text(studio.installed
                 ? "These controls use the agent files on this Mac."
                 : "Practice uses temporary files. Your agent settings stay unchanged.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(AgentID.allCases, id: \.self) { agent in
                Divider()
                agentRow(agent)
            }
            Divider()
            if !studio.installed {
                Button("Remove test link") { perform(.removeLink) }
                    .disabled(!studio.statuses.values.contains(.connected))
            }
            Text(studio.message ?? guidance).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            Spacer(minLength: 0)
        }.disabled(studio.busy)
    }

    private var guidance: String {
        if studio.statuses.values.contains(.outdated) { return "Repair restores the shared link for all connected agents." }
        if studio.statuses.values.contains(.conflict) { return "Another server uses filmcraft. Review its entry in your agent settings." }
        if studio.installed { return "Disconnect each agent before you delete FilmCraft." }
        if studio.statuses.values.contains(.connected) { return "Remove the test link to simulate a missing command." }
        return "Connect an agent. Remove the test link to see how repair works."
    }

    private func agentRow(_ agent: AgentID) -> some View {
        let status = studio.statuses[agent]
        return HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(agent.title).fontWeight(.medium)
                HStack(spacing: 5) {
                    Circle().fill(status == .connected ? Color.mint : status == .outdated ? accent : .secondary)
                        .frame(width: 7, height: 7)
                    Text(status?.label ?? "Checking…").font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
            switch status {
            case .disconnected: Button("Connect") { perform(.connect(agent)) }
            case .connected: Button("Disconnect") { perform(.disconnect(agent)) }
            case .outdated: Button("Repair") { perform(.repair) }
            case .unavailable(let reason): Image(systemName: "exclamationmark.triangle").help(reason)
            default: EmptyView()
            }
        }
    }

    private func perform(_ action: Studio.Action) {
        switch action {
        case .connect, .disconnect, .repair:
            if studio.installed { pending = action; return }
        default: break
        }
        Task { await studio.perform(action) }
    }
}
