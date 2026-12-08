import AppKit
import CoreGraphics
import Foundation

/// A display Windows programs can be shown on, numbered the way Wine's Mac driver numbers them.
///
/// Wine gives each Mac display its own Windows adapter (`macdrv_get_adapters`): the display with the
/// menu bar first, then the rest in the order macOS lists them, with mirrored displays left out.
/// Each adapter has one output. So a game that picks an output — Red Dead Redemption 2 writes
/// `adapterIndex` and `outputIndex` in its settings — picks the display whose numbers it's given
/// before it starts. (A Mac with two GPUs lists the first GPU's displays first; on Apple Silicon
/// there's one GPU.)
public struct Display: Identifiable, Sendable, Equatable {
    /// `CGDirectDisplayID`, for the CoreGraphics calls about it.
    public let id: CGDirectDisplayID
    /// The name macOS shows it by: "Built-in Retina Display", "L27h-4A".
    public let name: String
    /// `CGDisplayCreateUUIDFromDisplayID`: the same across sessions and cable order, unlike `id`.
    /// What a game's profile saves.
    public let uuid: String?
    /// The display with the menu bar.
    public let isMain: Bool
    /// The desktop size in points: what Windows programs see, before Retina mode doubles it.
    public let width: Int
    public let height: Int
    /// Pixels per point: 2 on a Retina display in its default mode.
    public let scale: Int
    /// Where Wine lists the display's adapter: a game's `adapterIndex`.
    public let adapterIndex: Int
    /// The display's only output: a game's `outputIndex`.
    public let outputIndex: Int

    public var size: String { "\(width)×\(height)" }
    public var isRetina: Bool { scale > 1 }
}

/// The Mac's displays, and which one a game was set to.
@MainActor
public enum Displays {
    /// The online displays, as Wine numbers them (`DisplayNumbering`).
    public static func current() -> [Display] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        let names = namesByDisplayID()
        return DisplayNumbering.numbered(ids.prefix(Int(count)).map { id in
            let mode = CGDisplayCopyDisplayMode(id)
            let width = mode?.width ?? Int(CGDisplayPixelsWide(id))
            let height = mode?.height ?? Int(CGDisplayPixelsHigh(id))
            return DisplayNumbering.Entry(
                id: id,
                name: names[id] ?? "Display \(id)",
                uuid: uuid(of: id),
                isMain: CGDisplayIsMain(id) != 0,
                isMirrored: CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay,
                width: width,
                height: height,
                scale: max((mode?.pixelWidth ?? width) / max(width, 1), 1))
        })
    }

    /// The display with the menu bar.
    public static func main() -> Display? {
        let displays = current()
        return displays.first(where: \.isMain) ?? displays.first
    }

    /// The display `uuid` names; the main display when nothing is saved or the saved one is gone
    /// (unplugged, or another Mac's). `fellBack` says the saved display is missing.
    public static func resolve(_ uuid: String?) -> (display: Display?, fellBack: Bool) {
        let displays = current()
        guard let uuid, !uuid.isEmpty else { return (displays.first(where: \.isMain) ?? displays.first, false) }
        if let match = displays.first(where: { $0.uuid == uuid }) { return (match, false) }
        return (displays.first(where: \.isMain) ?? displays.first, true)
    }

    /// The names macOS knows the displays by, by ID.
    private static func namesByDisplayID() -> [CGDirectDisplayID: String] {
        var names: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            names[CGDirectDisplayID(number.uint32Value)] = screen.localizedName
        }
        return names
    }

    private static func uuid(of id: CGDirectDisplayID) -> String? {
        CGDisplayCreateUUIDFromDisplayID(id).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
    }
}

/// Which display a window is on: it can straddle two when dragged between them.
enum DisplayGeometry {
    /// The display sharing the most area with `window`, or nil when the window is off every display.
    /// A window dragged between displays belongs to the one it mostly covers.
    static func displayID(for window: CGRect, among displays: [(id: CGDirectDisplayID, frame: CGRect)]) -> CGDirectDisplayID? {
        let best = displays.max { overlap(window, $0.frame) < overlap(window, $1.frame) }
        guard let best, overlap(window, best.frame) > 0 else { return nil }
        return best.id
    }

    private static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        max(0, min(a.maxX, b.maxX) - max(a.minX, b.minX))
            * max(0, min(a.maxY, b.maxY) - max(a.minY, b.minY))
    }
}

/// The numbering on its own, apart from the Mac's APIs, for tests.
enum DisplayNumbering {
    /// A display as CoreGraphics describes it.
    struct Entry: Sendable, Equatable {
        var id: CGDirectDisplayID
        var name: String
        var uuid: String?
        var isMain: Bool
        var isMirrored: Bool
        var width: Int
        var height: Int
        var scale: Int
    }

    /// `entries` as Wine lists them: the main display first, mirrors left out, numbered in order.
    static func numbered(_ entries: [Entry]) -> [Display] {
        var ordered = entries.filter { !$0.isMirrored }
        if let main = ordered.firstIndex(where: \.isMain) { ordered.insert(ordered.remove(at: main), at: 0) }
        return ordered.enumerated().map { index, entry in
            Display(id: entry.id, name: entry.name, uuid: entry.uuid, isMain: entry.isMain,
                    width: entry.width, height: entry.height, scale: entry.scale,
                    adapterIndex: index, outputIndex: 0)
        }
    }
}
