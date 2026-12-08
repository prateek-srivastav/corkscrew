import Foundation

/// Per-game launch settings.
public struct GameProfile: Codable, Sendable, Equatable {
    /// `nil` means Auto: pick from the game's detected graphics APIs.
    public var backendOverride: GraphicsBackend?
    /// D3DMetal and DXMT: exposes MetalFX upscaling to games through their DLSS option.
    public var metalFX: Bool
    /// Render at full Retina resolution (sharper, slower). Applied to the prefix registry before launch.
    public var retinaMode: Bool
    /// The display to open the game on (`Display.uuid`); nil is the main display. Saved instead of
    /// the display's ID, which changes with the cable order, so the choice survives a reconnect.
    /// Red Dead Redemption 2's settings carry it now (`adapterIndex`/`outputIndex`).
    public var displayUUID: String?
    /// Apple's Metal performance HUD (FPS, GPU time, memory).
    public var metalHUD: Bool
    /// Our CPU / RAM / GPU panel (`perf-overlay`) while the game runs.
    public var performanceOverlay: Bool
    /// Tell games Rosetta supports AVX/AVX2; some refuse to start without it.
    public var advertiseAVX: Bool
    /// Wine debug output in the launch log (slower).
    public var verboseLogging: Bool
    /// Steam's in-game overlay (Shift-Tab, screenshots, notifications). Off, Steam's renderer DLL
    /// isn't loaded into the game, so it doesn't wrap the game's swap chain and draw every frame.
    public var steamOverlay: Bool
    /// Mods and overlays hook a game's graphics by patching D3DMetal's functions, which lie outside
    /// Wine's memory. On, Wine lets the game make them writable, in its own process only; off, it
    /// refuses, as it always did.
    public var modHooks: Bool
    public var arguments: [String]
    /// Extra environment variables; these win over everything the app sets.
    public var environment: [String: String]

    public init(
        backendOverride: GraphicsBackend? = nil,
        metalFX: Bool = false,
        retinaMode: Bool = false,
        displayUUID: String? = nil,
        metalHUD: Bool = false,
        performanceOverlay: Bool = false,
        advertiseAVX: Bool = true,
        verboseLogging: Bool = false,
        steamOverlay: Bool = false,
        modHooks: Bool = false,
        arguments: [String] = [],
        environment: [String: String] = [:]
    ) {
        self.backendOverride = backendOverride
        self.metalFX = metalFX
        self.retinaMode = retinaMode
        self.displayUUID = displayUUID
        self.metalHUD = metalHUD
        self.performanceOverlay = performanceOverlay
        self.advertiseAVX = advertiseAVX
        self.verboseLogging = verboseLogging
        self.steamOverlay = steamOverlay
        self.modHooks = modHooks
        self.arguments = arguments
        self.environment = environment
    }

    /// Profiles are saved in `library.json`; settings added later get their defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = GameProfile()
        backendOverride = try c.decodeIfPresent(GraphicsBackend.self, forKey: .backendOverride)
        metalFX = try c.decodeIfPresent(Bool.self, forKey: .metalFX) ?? defaults.metalFX
        retinaMode = try c.decodeIfPresent(Bool.self, forKey: .retinaMode) ?? defaults.retinaMode
        displayUUID = try c.decodeIfPresent(String.self, forKey: .displayUUID) ?? defaults.displayUUID
        metalHUD = try c.decodeIfPresent(Bool.self, forKey: .metalHUD) ?? defaults.metalHUD
        performanceOverlay = try c.decodeIfPresent(Bool.self, forKey: .performanceOverlay) ?? defaults.performanceOverlay
        advertiseAVX = try c.decodeIfPresent(Bool.self, forKey: .advertiseAVX) ?? defaults.advertiseAVX
        verboseLogging = try c.decodeIfPresent(Bool.self, forKey: .verboseLogging) ?? defaults.verboseLogging
        steamOverlay = try c.decodeIfPresent(Bool.self, forKey: .steamOverlay) ?? defaults.steamOverlay
        modHooks = try c.decodeIfPresent(Bool.self, forKey: .modHooks) ?? defaults.modHooks
        arguments = try c.decodeIfPresent([String].self, forKey: .arguments) ?? defaults.arguments
        environment = try c.decodeIfPresent([String: String].self, forKey: .environment) ?? defaults.environment
    }

    /// The settings a program added by hand starts with: Auto graphics, and MetalFX when Auto picks
    /// D3DMetal, as for Steam games (`Steam.detectedProfile`). MetalFX only acts when the game offers
    /// DLSS and the player picks it.
    public static func detected(for program: URL) -> GameProfile {
        let backend = try? GameDetector.inspect(executable: program).recommendedBackend
        return GameProfile(metalFX: backend == .d3dmetal)
    }
}
