import SwiftUI

@main
@MainActor
enum Launcher {
    static func main() throws {
        guard FileManager.default.isExecutableFile(atPath: FilmCraft.helper.path) else {
            throw DemoError("Run Examples/FilmCraft/build.sh. Start FilmCraft.app from .build/demo.")
        }
        let practice = try Practice()
        if CommandLine.arguments.contains("--check") {
            Task {
                do {
                    try await practice.check()
                    practice.clean()
                    exit(0)
                } catch {
                    practice.clean()
                    FileHandle.standardError.write(Data("\(error)\n".utf8))
                    exit(1)
                }
            }
            dispatchMain()
        }
        let app = NSApplication.shared
        let delegate = FilmCraftApp(practice: practice)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
        practice.clean()
    }
}

@MainActor
final class FilmCraftApp: NSObject, NSApplicationDelegate {
    private let practice: Practice
    private let studio: Studio
    private var window: NSWindow?

    init(practice: Practice) {
        self.practice = practice
        studio = Studio(practice: practice)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let snapshot = CommandLine.arguments.contains("--snapshot")
        let view = NSHostingView(rootView: StudioView(studio: studio))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                              styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.contentView = view
        window.title = "FilmCraft"
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.center()
        self.window = window
        if !snapshot {
            let menu = NSMenu()
            let appMenu = NSMenu()
            appMenu.addItem(withTitle: "Quit FilmCraft", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            let item = NSMenuItem()
            menu.addItem(item)
            item.submenu = appMenu
            NSApp.mainMenu = menu
            NSApp.setActivationPolicy(.regular)
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }

        Task {
            await studio.perform(.refresh)
            await studio.render()
            if snapshot {
                do {
                    await studio.perform(.connect(.codex))
                    guard studio.image != nil, studio.statuses[.codex] == .connected else {
                        throw DemoError("Cannot prepare the practice preview.")
                    }
                    view.layoutSubtreeIfNeeded()
                    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                        throw DemoError("Cannot capture the preview.")
                    }
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    guard let png = bitmap.representation(using: .png, properties: [:]) else {
                        throw DemoError("Cannot encode the preview.")
                    }
                    FileHandle.standardOutput.write(png)
                    NSApp.terminate(nil)
                } catch {
                    practice.clean()
                    FileHandle.standardError.write(Data("\(error)\n".utf8))
                    exit(1)
                }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { practice.clean() }
}
