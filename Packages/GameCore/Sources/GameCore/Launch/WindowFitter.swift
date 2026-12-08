import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Fits a running game's window to a display, with the Accessibility permission the Mac requires
/// to change another process's window. Corkscrew works without it: it still remembers where the
/// player moved the window and opens the game there next time.
public enum WindowFitter {
    public static var isAuthorized: Bool { AXIsProcessTrusted() }

    /// Asks macOS for Accessibility, showing the system prompt once. Returns whether it's allowed.
    @discardableResult
    public static func requestAuthorization() -> Bool {
        // The value of kAXTrustedCheckOptionPrompt; the global itself isn't concurrency-safe.
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    /// Sizes the main window of `pid` to `display` and moves it to that display's origin. Wine's
    /// borderless windows keep the size the game was given at launch when dragged to another
    /// display, so this is what makes a dragged window fill the larger one.
    /// Returns whether the window was resized.
    @discardableResult
    public static func fit(pid: pid_t, to display: Display) -> Bool {
        guard isAuthorized else { return false }
        let app = AXUIElementCreateApplication(pid)
        guard let windows = value(of: kAXWindowsAttribute, in: app) as? [AXUIElement] else { return false }
        let window = windows.first { isMain($0) } ?? windows.first
        guard let window else { return false }
        let frame = CGDisplayBounds(display.id)
        var size = CGSize(width: frame.width, height: frame.height)
        guard let value = AXValueCreate(.cgSize, &size),
              AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value) == .success else { return false }
        var origin = CGPoint(x: frame.minX, y: frame.minY)
        if let position = AXValueCreate(.cgPoint, &origin) {
            _ = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
        }
        return true
    }

    private static func isMain(_ window: AXUIElement) -> Bool {
        (value(of: kAXMainAttribute, in: window) as? NSNumber)?.boolValue ?? false
    }

    private static func value(of attribute: String, in element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }
}
