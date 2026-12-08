import CoreGraphics
import Testing
@testable import GameCore

struct DisplaysTests {
    private func entry(_ id: CGDirectDisplayID, _ name: String, main: Bool = false, mirrored: Bool = false,
                       width: Int = 1512, height: Int = 982, scale: Int = 2) -> DisplayNumbering.Entry {
        DisplayNumbering.Entry(id: id, name: name, uuid: "UUID-\(id)", isMain: main, isMirrored: mirrored,
                               width: width, height: height, scale: scale)
    }

    /// Wine's Mac driver numbers the display with the menu bar first, then the rest as macOS lists
    /// them, and leaves mirrored ones out: a game's adapter picks the display that way.
    @Test func numbersTheMainDisplayFirstAndLeavesMirrorsOut() {
        let displays = DisplayNumbering.numbered([
            entry(3, "L27h-4A", width: 2560, height: 1440, scale: 1),
            entry(1, "Built-in Retina Display", main: true),
            entry(5, "Mirrored", mirrored: true),
        ])
        #expect(displays.map(\.name) == ["Built-in Retina Display", "L27h-4A"])
        #expect(displays.map(\.adapterIndex) == [0, 1])
        #expect(displays.allSatisfy { $0.outputIndex == 0 }, "one output per display")
        #expect(displays.map(\.isMain) == [true, false])
        #expect(displays.map(\.size) == ["1512×982", "2560×1440"])
        #expect(displays.map(\.isRetina) == [true, false])
    }

    /// A window dragged across the boundary belongs to whichever display it mostly covers.
    @Test func aDraggedWindowBelongsToTheDisplayItMostlyCovers() {
        let displays = [(id: UInt32(1), frame: CGRect(x: 0, y: 0, width: 1512, height: 982)),
                        (id: UInt32(2), frame: CGRect(x: 1512, y: -98, width: 1920, height: 1080))]
        #expect(DisplayGeometry.displayID(for: CGRect(x: 1200, y: 100, width: 600, height: 800), among: displays) == 1)
        #expect(DisplayGeometry.displayID(for: CGRect(x: 1700, y: 100, width: 1200, height: 800), among: displays) == 2)
        #expect(DisplayGeometry.displayID(for: CGRect(x: -800, y: 100, width: 200, height: 200), among: displays) == nil)
        #expect(DisplayGeometry.displayID(for: CGRect(x: 0, y: 0, width: 100, height: 100), among: []) == nil)
    }

    /// A Mac whose only display is a mirrored one, or with none plugged in, still numbers what it has.
    @Test func numbersWhatIsLeftWhenTheOnlyDisplayIsMirrored() {
        #expect(DisplayNumbering.numbered([entry(1, "Laptop", main: true, mirrored: true)]).isEmpty)
        let displays = DisplayNumbering.numbered([entry(7, "Headless"), entry(9, "Other")])
        #expect(displays.map(\.name) == ["Headless", "Other"])
        #expect(displays.map(\.adapterIndex) == [0, 1])
        #expect(displays.allSatisfy { !$0.isMain })
    }
}
