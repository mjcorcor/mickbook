import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Photos dropped on the Dock icon or opened with "Open With → Mickbook".
    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in AppModel.shared.open(urls) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct MickbookApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @MainActor private var model: AppModel { AppModel.shared }

    var body: some Scene {
        Window("Mickbook", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 900, minHeight: 620)
        }
        .defaultSize(width: 1320, height: 860)
        .commands { MickbookCommands(model: model) }
    }
}

struct MickbookCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open Photos…") { model.showOpenPanel() }
                .keyboardShortcut("o")
            Button("Import LUT…") { model.showImportLUTPanel() }
        }
        CommandGroup(replacing: .saveItem) {
            Button("Export…") { model.beginExport(all: false) }
                .keyboardShortcut("e")
                .disabled(model.photo == nil)
            Button("Export All…") { model.beginExport(all: true) }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(model.photos.count < 2)
            Divider()
            Button("Close Photo") { if let i = model.current { model.close(i) } }
                .keyboardShortcut(.delete)
                .disabled(model.photo == nil)
        }
        CommandMenu("Style") {
            Button("Next Style") { model.step(style: 1) }
                .keyboardShortcut("]")
            Button("Previous Style") { model.step(style: -1) }
                .keyboardShortcut("[")
            Button("Favorite") { model.toggleFavorite() }
                .keyboardShortcut("d")
            Button("Original") { model.setLook("none") }
                .keyboardShortcut("0")
            Divider()
            Button("Apply to All Photos") { model.applyToAll() }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(model.photos.count < 2)
            Button("Save Style as .cube…") { model.saveCube() }
            Button("Import LUT…") { model.showImportLUTPanel() }
        }
        CommandMenu("Photo") {
            Button("Next Photo") { model.step(photo: 1) }
                .keyboardShortcut(.downArrow)
            Button("Previous Photo") { model.step(photo: -1) }
                .keyboardShortcut(.upArrow)
            Divider()
            Button("Reset Adjustments") { model.resetAdjustments() }
                .keyboardShortcut("r", modifiers: [.command, .option])
            Button("Show in Finder") { if let p = model.photo { NSWorkspace.shared.activateFileViewerSelecting([p.url]) } }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model.photo == nil)
        }
    }
}
