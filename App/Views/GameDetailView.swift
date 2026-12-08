import GameCore
import SwiftUI

/// A game's launch settings and logs: the side panel in Advanced mode. Play and the launch status are in the Library's hero.
struct GameDetailView: View {
    @Environment(AppModel.self) private var model
    let game: Game
    @State private var arguments = ""
    @State private var selectedLog: URL?
    @State private var logs: [URL] = []
    @State private var isConfirmingRDR2Restore = false
    @State private var restoredRDR2Settings = false
    @State private var displays: [Display] = []

    var body: some View {
        let session = model.session(for: game)
        let isActive = session?.isActive == true
        let state = model.installState(of: game)
        Form {
            Section {
                HStack(spacing: 14) {
                    GameIcon(game: game, size: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("Name", text: binding(\.name)).labelsHidden()
                            .font(.title3.weight(.semibold)).textFieldStyle(.plain)
                        Text(game.store?.appID != nil ? "Starts through Steam" : game.executable.lastPathComponent)
                            .font(.subheadline).foregroundStyle(.secondary)
                            .help((game.store == nil ? game.executable : game.iconSource ?? game.executable).path)
                    }
                }
                if isActive {
                    Label("Settings are locked while it runs.", systemImage: "lock")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }

            Section("Launch") {
                LabeledContent("Bottle") {
                    HStack(spacing: 4) {
                        if model.bottle(for: game)?.kind == .isolated { Image(systemName: "lock.shield").help("Isolated") }
                        Text(model.bottle(for: game)?.name ?? "Missing")
                    }
                }
                Picker("Graphics", selection: binding(\.profile.backendOverride)) {
                    Text("Automatic").tag(GraphicsBackend?.none)
                    ForEach(availableBackends, id: \.self) { backend in
                        Text(backend.displayName).tag(Optional(backend))
                    }
                }
                Toggle("MetalFX upscaling (D3DMetal and DXMT, via the game's DLSS option)", isOn: binding(\.profile.metalFX))
                Toggle("Retina resolution", isOn: binding(\.profile.retinaMode))
                    .help("The game sees the display's full pixel resolution: sharper, much more GPU work. Applies to the whole bottle.")
                // Which display the game opens on. Only RDR2's settings carry it so far: they name
                // their adapter and output, one per Mac display in Wine.
                if model.isRDR2(game), displays.filter({ $0.uuid != nil }).count > 1 {
                    Picker("Display", selection: binding(\.profile.displayUUID)) {
                        Text("Main display").tag(String?.none)
                        ForEach(displays.filter { $0.uuid != nil }) { display in
                            Text(display.name).tag(display.uuid)
                        }
                    }
                    .help("Red Dead Redemption 2 opens on this display, at its desktop size. Moving its window while you play also changes it, for the next launch.")
                    if let uuid = game.profile.displayUUID, !displays.contains(where: { $0.uuid == uuid }) {
                        Text("That display isn't connected: the game opens on the main display until it's back.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !WindowFitter.isAuthorized {
                        Button("Allow Resizing Game Windows…") { WindowFitter.requestAuthorization() }
                            .help("Accessibility lets Corkscrew resize the game's window as you move it to another display. Without it, the game still opens there the next time you play.")
                    }
                }
                Toggle("Metal HUD (FPS)", isOn: binding(\.profile.metalHUD))
                    .help("Drawn by the game itself: no window over it, so it costs the game nothing more.")
                // A window over a fullscreen game can stop macOS showing its frames directly (the HUD
                // then says Composited instead of Direct).
                Toggle("CPU / RAM / GPU overlay", isOn: binding(\.profile.performanceOverlay))
                    .help("A small window over the game. It can cost a little speed; for FPS alone, the Metal HUD costs nothing.")
                Toggle("Advertise AVX", isOn: binding(\.profile.advertiseAVX))
                Toggle("Steam overlay (Shift-Tab)", isOn: binding(\.profile.steamOverlay))
                    .help("Steam's overlay sits between the game and the graphics layer and draws every frame. Off is faster. Games started from Steam's window follow the setting Steam was started with.")
                Toggle("Mod hooks", isOn: binding(\.profile.modHooks))
                    .help("For mods and overlays that hook the game's graphics, such as editors. Turns on by itself when a mod's hook crashes the game.")
                Toggle("Wine error output in the log", isOn: binding(\.profile.verboseLogging))
                TextField("Arguments", text: $arguments, prompt: Text("-dx11 -windowed"))
                    .onSubmit(saveArguments)
                    .onChange(of: arguments) { saveArguments() }
            }
            .disabled(isActive)

            if model.isRDR2(game), state == .installed {
                Section("Graphics Settings") {
                    let gameIsRunning = model.isRunning(game)
                    let isTested = model.rdr2HasTestedSettings.contains(game.id)
                    Button("Restore Tested Graphics Settings…") { isConfirmingRDR2Restore = true }
                        .disabled(gameIsRunning || isTested)
                    Text(gameIsRunning
                         ? "Quit the game first: it saves its own settings when it quits."
                         : restoredRDR2Settings
                         ? "Restored. The game starts filling this Mac's screen."
                         : isTested
                         ? "The game has the tested settings."
                         : "If the game starts in a small window at low quality, it has reset its settings "
                           + "(after a launch that didn't shut down cleanly, such as Cancel on its graphics driver prompt). "
                           + "This puts back a borderless window filling the screen and the tested quality settings.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                // Once the game has run again, its settings are its own again.
                .onChange(of: model.isRunning(game)) { restoredRDR2Settings = false }
                .confirmRDR2Restore(isPresented: $isConfirmingRDR2Restore, game: game) { restoredRDR2Settings = $0 }
            }

            Section("Logs") {
                if logs.isEmpty {
                    Text("No launches yet.").foregroundStyle(.secondary)
                } else {
                    Picker("Launch", selection: $selectedLog) {
                        ForEach(logs, id: \.self) { log in
                            Text(LaunchLogLabel.text(for: log)).tag(Optional(log))
                        }
                    }
                    if let selectedLog {
                        LogView(file: selectedLog, isLive: isActive && selectedLog == session?.log)
                            .frame(height: 320)
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([selectedLog]) }
                    }
                }
            }

            Section {
                Button("Show Program in Finder") { NSWorkspace.shared.activateFileViewerSelecting([game.iconSource ?? game.executable]) }
                    .disabled(state != .installed)
                if game.store == nil {
                    Button("Change Program (.exe)…") { model.programChange = game }
                        .disabled(isActive)
                }
                Button("Remove from Library", role: .destructive) { model.remove(game) }
                    .disabled(isActive)
            }
        }
        .panelForm()
        .onAppear {
            arguments = ArgumentText.join(game.profile.arguments)
            displays = Displays.current()
            refreshLogs()
        }
        .onChange(of: session?.log) { refreshLogs() }
    }

    private var availableBackends: [GraphicsBackend] {
        guard let bottle = model.bottle(for: game),
              let engine = try? RuntimeStore(paths: model.paths).engine(id: bottle.engineID)
        else { return [.wined3d] }
        let available = ComponentCatalog.availableBackends(of: engine)
        return [GraphicsBackend.d3dmetal, .dxmt, .dxvk, .wined3d].filter(available.contains)
    }

    private func binding<T>(_ keyPath: WritableKeyPath<Game, T>) -> Binding<T> {
        Binding(
            get: { (model.games.first { $0.id == game.id } ?? game)[keyPath: keyPath] },
            set: { value in
                var updated = model.games.first { $0.id == game.id } ?? game
                updated[keyPath: keyPath] = value
                model.update(updated)
            }
        )
    }

    private func saveArguments() {
        binding(\.profile.arguments).wrappedValue = ArgumentText.split(arguments)
    }

    private func refreshLogs() {
        logs = LaunchLogs.list(for: game.id, paths: model.paths)
        if selectedLog == nil || !logs.contains(selectedLog!) { selectedLog = logs.first }
        if let current = model.session(for: game)?.log { selectedLog = current }
    }
}

enum LaunchLogLabel {
    /// "launch-2026-10-08_02-34-45.log" → "8 Oct 2026 at 02:34:45".
    static func text(for log: URL) -> String {
        let stamp = log.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "launch-", with: "")
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        guard let date = parser.date(from: stamp) else { return log.lastPathComponent }
        return date.formatted(date: .abbreviated, time: .standard)
    }
}

/// Program arguments as one line: split on spaces, with "double quotes" around arguments that contain them.
enum ArgumentText {
    static func split(_ text: String) -> [String] {
        var arguments: [String] = []
        var current = ""
        var quoted = false
        var hasArgument = false
        for character in text {
            if character == "\"" {
                quoted.toggle()
                hasArgument = true
            } else if character.isWhitespace, !quoted {
                if hasArgument { arguments.append(current) }
                current = ""
                hasArgument = false
            } else {
                current.append(character)
                hasArgument = true
            }
        }
        if hasArgument { arguments.append(current) }
        return arguments
    }

    static func join(_ arguments: [String]) -> String {
        arguments.map { $0.isEmpty || $0.contains(where: \.isWhitespace) ? "\"\($0)\"" : $0 }.joined(separator: " ")
    }
}
