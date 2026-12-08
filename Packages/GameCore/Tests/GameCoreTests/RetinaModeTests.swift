import Foundation
import Testing
@testable import GameCore

struct RetinaModeTests {
    // Trimmed from a real bottle's user.reg.
    static let userReg = #"""
    WINE REGISTRY Version 2
    ;; All keys relative to REGISTRY\\User\\S-1-5-21-0-0-0-1000

    [Software\\Wine\\AppDefaults\\game.exe\\Mac Driver] 1791375586
    "RetinaMode"="n"

    [Software\\Wine\\Mac Driver] 1791375602
    #time=1dd56562de058e0
    "AllowSetGamma"=dword:00000000
    "RetinaMode"="y"

    [Software\\Wine\\Mac Driver\\Extra] 1791375603
    "Other"="1"

    """#

    @Test func readsValuesFromTheirOwnKeyOnly() {
        let value = { (name: String, key: String) in WineRegistry.value(name, inKey: key, text: Self.userReg) }
        #expect(value("RetinaMode", #"Software\Wine\Mac Driver"#) == "y")
        #expect(value("retinamode", #"SOFTWARE\Wine\mac driver"#) == "y")
        #expect(value("AllowSetGamma", #"Software\Wine\Mac Driver"#) == "dword:00000000")
        // A subkey's values and the per-app key don't leak into the parent.
        #expect(value("Other", #"Software\Wine\Mac Driver"#) == nil)
        #expect(value("RetinaMode", #"Software\Wine\AppDefaults\game.exe\Mac Driver"#) == "n")
        #expect(value("RetinaMode", #"Software\Wine\Missing"#) == nil)
    }

    @Test func readsOnOffLikeWine() {
        for on in ["y", "Yes", "t", "true", "1"] { #expect(WineRegistry.isTrue(on)) }
        for off in ["n", "no", "f", "0", "", nil] as [String?] { #expect(!WineRegistry.isTrue(off)) }
    }

    @Test func readsTheBottleSetting() throws {
        try withTempDir { prefix in
            #expect(!RetinaMode.isEnabled(prefix: prefix))  // no user.reg yet
            try prefix.appending(path: "user.reg").write(Self.userReg)
            #expect(RetinaMode.isEnabled(prefix: prefix))
            try prefix.appending(path: "user.reg").write(Self.userReg.replacingOccurrences(of: #""RetinaMode"="y""#, with: ""))
            #expect(!RetinaMode.isEnabled(prefix: prefix))  // missing means off
        }
    }

    @Test func readsReplyOfRegQuery() {
        let log = """
        # command: /runtime/bin/wine reg query HKCU\\Software\\Wine\\Mac Driver /v RetinaMode
        # WINEDEBUG=-all

        HKEY_CURRENT_USER\\Software\\Wine\\Mac Driver
            RetinaMode    REG_SZ    y

        """
        #expect(RetinaMode.queriedValue(in: log) == "y")
        #expect(RetinaMode.queriedValue(in: log.replacingOccurrences(of: "\n", with: "\r\n")) == "y")  // as reg.exe writes it
        #expect(RetinaMode.queriedValue(in: "reg: Unable to find the specified registry key or value") == nil)
    }

    @Test func detectsARunningBottleByItsServerSocket() throws {
        try withTempDir { root in
            let prefix = try root.appending(path: "prefix").makeDirectory()
            let base = root.appending(path: "wine-uid")
            #expect(!WineServer.isRunning(prefix: prefix, base: base))
            let server = try WineServer.directory(forPrefix: prefix, base: base)
            try server.appending(path: "lock").write("")  // left behind after the server exits
            #expect(!WineServer.isRunning(prefix: prefix, base: base))
            try server.appending(path: "socket").write("")
            #expect(WineServer.isRunning(prefix: prefix, base: base))
        }
    }

    @Test func storesTheSettingWithWineReg() {
        #expect(RetinaMode.command(enabled: true)
                == ["reg", "add", #"HKCU\Software\Wine\Mac Driver"#, "/v", "RetinaMode", "/t", "REG_SZ", "/d", "y", "/f"])
        #expect(RetinaMode.command(enabled: false).suffix(3) == ["/d", "n", "/f"])
    }

    @Test func emulatesModesWithRetinaOffOnOurRuntimeOnly() throws {
        try withTempDir { root in
            let engine = Engine(id: "test", root: root, architecture: .x86_64)
            let win32u = root.appending(path: "lib/wine/x86_64-unix/win32u.so")
            #expect(ModeEmulation.wanted(retinaMode: true, engine: engine) == false)
            #expect(ModeEmulation.wanted(retinaMode: false, engine: engine) == nil)  // no runtime
            try win32u.write("\u{7F}ELF stock win32u")
            #expect(ModeEmulation.wanted(retinaMode: false, engine: engine) == nil)
            try win32u.write("...Corkscrew: emulated modes up to %ux%u\n...")
            #expect(ModeEmulation.wanted(retinaMode: false, engine: engine) == true)
            #expect(ModeEmulation.wanted(retinaMode: true, engine: engine) == false)
        }
    }

    @Test func readsAndStoresModeEmulation() throws {
        try withTempDir { prefix in
            #expect(!ModeEmulation.isEnabled(prefix: prefix))
            try prefix.appending(path: "user.reg").write(Self.userReg + #"""

            [Software\\Wine\\X11 Driver] 1791375610
            "EmulateModeset"="Y"

            """#)
            #expect(ModeEmulation.isEnabled(prefix: prefix))
        }
        #expect(ModeEmulation.command(enabled: true)
                == ["reg", "add", #"HKCU\Software\Wine\X11 Driver"#, "/v", "EmulateModeset", "/t", "REG_SZ", "/d", "y", "/f"])
        #expect(ModeEmulation.command(enabled: false).suffix(3) == ["/d", "n", "/f"])
    }

    /// Wine doubles every display's desktop while Retina mode is on, so a game on a 1× monitor gets
    /// twice its size: the size the game's window is fitted to has to say so.
    @Test func doublesTheChosenDisplaysDesktopOnlyInRetinaMode() {
        let external = Display(id: 3, name: "L27h-4A", uuid: "UUID-3", isMain: false,
                               width: 2560, height: 1440, scale: 1, adapterIndex: 1, outputIndex: 0)
        let plain = RetinaMode.desktopSize(enabled: false, display: external)
        #expect(plain.width == 2560 && plain.height == 1440)
        let retina = RetinaMode.desktopSize(enabled: true, display: external)
        #expect(retina.width == 5120 && retina.height == 2880)
    }
}
