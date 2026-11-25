import Foundation
import Testing
@testable import GameCore

struct RockstarLauncherTests {
    private func builtin(_ name: String) -> Data {
        Data(count: 0x40) + Data("Wine builtin DLL".utf8) + Data(name.utf8)
    }

    @Test func copiesWinesDirect3DIntoSystem32AsPlainDLLs() throws {
        try withTempDir { root in
            let runtime = root.appending(path: "runtime")
            let wined3d = runtime.appending(path: "lib/wine-backends/wined3d/x86_64-windows")
            for dll in RockstarLauncher.dlls { try wined3d.appending(path: "\(dll).dll").write(builtin(dll)) }
            let engine = Engine(id: "winecx-test", root: runtime, architecture: .x86_64)
            let prefix = root.appending(path: "prefix")
            let system32 = prefix.appending(path: "drive_c/windows/system32")
            try system32.appending(path: "dxgi.dll").write(builtin("dxgi"))

            #expect(try RockstarLauncher.installDLLs(prefix: prefix, engine: engine))
            let dxgi = try Data(contentsOf: system32.appending(path: "dxgi.dll"))
            #expect(dxgi == Data(count: 0x50) + Data("dxgi".utf8), "the builtin mark is gone, the rest is Wine's")
            #expect(FileManager.default.fileExists(atPath: system32.appending(path: "d3d12core.dll").path))
            #expect(try RockstarLauncher.installDLLs(prefix: prefix, engine: engine) == false, "nothing to do the second time")

            // Updating the bottle puts Wine's builtin back.
            try system32.appending(path: "d3d11.dll").write(builtin("d3d11"))
            #expect(try RockstarLauncher.installDLLs(prefix: prefix, engine: engine))
        }
    }

    @Test func isNeededOnceAGameShipsTheLauncherOrItsInstalled() throws {
        try withTempDir { root in
            let prefix = root.appending(path: "prefix")
            let steam = prefix.appending(path: "drive_c/Program Files (x86)/Steam")
            try steam.appending(path: "steam.exe").write(PEBuilder().build())
            try steam.appending(path: "steamapps/appmanifest_1174180.acf").write(
                "\"AppState\"\n{\n\t\"appid\"\t\t\"1174180\"\n\t\"name\"\t\t\"Red Dead Redemption 2\"\n\t\"installdir\"\t\t\"Red Dead Redemption 2\"\n}")
            let game = steam.appending(path: "steamapps/common/Red Dead Redemption 2")
            try game.appending(path: "RDR2.exe").write(PEBuilder().build())
            #expect(RockstarLauncher.isNeeded(prefix: prefix) == false)

            try game.appending(path: "Redistributables/Rockstar-Games-Launcher.exe").write(PEBuilder().build())
            #expect(RockstarLauncher.isNeeded(prefix: prefix), "Steam installs it on the game's first launch")

            try FileManager.default.removeItem(at: game.appending(path: "Redistributables"))
            try prefix.appending(path: "drive_c/Program Files/Rockstar Games/Launcher/Launcher.exe").write(PEBuilder().build())
            #expect(RockstarLauncher.isNeeded(prefix: prefix))
        }
    }

    @Test func registrySettingsForBothPrograms() throws {
        let file = RockstarLauncher.registryFile
        #expect(file.contains(#"[HKEY_CURRENT_USER\Software\Wine\AppDefaults\Launcher.exe\DllOverrides]"#))
        #expect(file.contains(#"[HKEY_CURRENT_USER\Software\Wine\AppDefaults\SocialClubHelper.exe\Direct3D]"#))
        #expect(file.contains(#""d3d12core"="native""#))
        #expect(file.contains(#""nvapi64"="""#), "D3DMetal's NVIDIA stand-in is off for them")
        #expect(RockstarLauncher.overrides(for: "Launcher.exe").first { $0.dll == "d3d11" }?.order == "native")
        #expect(RockstarLauncher.overrides(for: "SocialClubHelper.exe").first { $0.dll == "d3d11" }?.order == "",
                "Chromium draws in software")

        try withTempDir { root in
            // What wineserver saves after importing it.
            var saved = "WINE REGISTRY Version 2\n"
            for program in RockstarLauncher.programs {
                saved += "\n[Software\\\\Wine\\\\AppDefaults\\\\\(program)\\\\Direct3D] 1791420451\n\"renderer\"=\"gl\"\n"
                saved += "\n[Software\\\\Wine\\\\AppDefaults\\\\\(program)\\\\DllOverrides] 1791420451\n"
                saved += RockstarLauncher.overrides(for: program).map { "\"\($0.dll)\"=\"\($0.order)\"\n" }.joined()
            }
            try root.appending(path: "user.reg").write(saved)
            #expect(RockstarLauncher.isRegistrySet(prefix: root))
            try root.appending(path: "user.reg").write(saved.replacingOccurrences(of: "\"d3d12core\"=\"native\"", with: ""))
            #expect(RockstarLauncher.isRegistrySet(prefix: root) == false)
            // Saved before the vendor libraries were turned off: set again.
            try root.appending(path: "user.reg").write(saved.replacingOccurrences(of: "\"nvapi64\"=\"\"", with: ""))
            #expect(RockstarLauncher.isRegistrySet(prefix: root) == false)
        }
    }

    @Test func rdr2RunsOnDirectX12() throws {
        try withTempDir { prefix in
            let file = RockstarLauncher.rdr2Settings(prefix: prefix)

            // Before the first launch: the tested settings.
            #expect(try RockstarLauncher.ensureDX12(prefix: prefix))
            #expect(try String(contentsOf: file, encoding: .utf8) == RockstarLauncher.rdr2TestedSettings)
            #expect(try RockstarLauncher.ensureDX12(prefix: prefix) == false, "they already use DirectX 12")

            // The game's own file, switched to Vulkan in its menu: only the API changes.
            let vulkan = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\r\n\r\n<rage__fwuiSystemSettingsCollection>\r\n"
                + "  <advancedGraphics>\r\n    <API>kSettingAPI_Vulkan</API>\r\n    <locked value=\"true\" />\r\n"
                + "  </advancedGraphics>\r\n</rage__fwuiSystemSettingsCollection>"
            try file.write(vulkan)
            #expect(try RockstarLauncher.ensureDX12(prefix: prefix))
            #expect(try String(contentsOf: file, encoding: .utf8)
                    == vulkan.replacingOccurrences(of: "kSettingAPI_Vulkan", with: "kSettingAPI_DX12"))
            #expect(try RockstarLauncher.ensureDX12(prefix: prefix) == false, "nothing to do the second time")
        }
    }

    @Test func rdr2sBorderlessWindowFillsTheDesktop() throws {
        try withTempDir { prefix in
            let file = RockstarLauncher.rdr2Settings(prefix: prefix)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            func settings(windowed: String, width: Int, height: Int) -> String {
                ["<rage__fwuiSystemSettingsCollection>", "  <video>", "    <resolutionIndex value=\"0\" />",
                 "    <screenWidth value=\"\(width)\" />", "    <screenHeight value=\"\(height)\" />",
                 "    <screenWidthWindowed value=\"\(width)\" />", "    <screenHeightWindowed value=\"\(height)\" />",
                 "    <windowed value=\"\(windowed)\" />", "  </video>", "</rage__fwuiSystemSettingsCollection>"]
                    .joined(separator: "\r\n")
            }
            let desktop = (width: 1512, height: 982)

            // Safe Mode's borderless 1147×745: a small window mid-screen.
            try file.write(settings(windowed: "2", width: 1147, height: 745))
            #expect(try RockstarLauncher.fitWindow(prefix: prefix, desktop: desktop))
            #expect(try String(contentsOf: file, encoding: .utf8) == settings(windowed: "2", width: 1512, height: 982))
            #expect(try RockstarLauncher.fitWindow(prefix: prefix, desktop: desktop) == false, "nothing to do the second time")

            // Fullscreen and windowed keep the player's resolution, except for the tested settings'
            // first launch.
            for windowed in ["0", "1"] {
                try file.write(settings(windowed: windowed, width: 1147, height: 745))
                #expect(try RockstarLauncher.fitWindow(prefix: prefix, desktop: desktop) == false)
                #expect(try RockstarLauncher.fitWindow(prefix: prefix, desktop: desktop, anyScreenType: true))
                #expect(try String(contentsOf: file, encoding: .utf8) == settings(windowed: windowed, width: 1512, height: 982))
            }
            try FileManager.default.removeItem(at: file)
            #expect(try RockstarLauncher.fitWindow(prefix: prefix, desktop: desktop, anyScreenType: true) == false, "no settings yet")
        }
    }

    @Test func rdr2sTestedSettingsFitAnyMac() throws {
        let settings = RockstarLauncher.rdr2TestedSettings
        #expect(settings.contains("<API>kSettingAPI_DX12</API>"))
        #expect(RockstarLauncher.settingValue("windowed", in: settings) == RockstarLauncher.borderless,
                "a Mission Control swipe while it starts can't knock it out of fullscreen")
        #expect(!settings.contains("\r"), "line endings as the game writes them")
        for machineSpecific in ["refreshRate", "videoCardDescription"] {
            #expect(!settings.contains(machineSpecific), "the game fills in \(machineSpecific) for each Mac")
        }

        // Made on a 1512×982 desktop: every launch gives the borderless window this Mac's.
        try withTempDir { prefix in
            try RockstarLauncher.ensureDX12(prefix: prefix)
            #expect(try RockstarLauncher.fitWindow(prefix: prefix, desktop: (width: 1800, height: 1169)))
            let text = try String(contentsOf: RockstarLauncher.rdr2Settings(prefix: prefix), encoding: .utf8)
            for (name, value) in [("screenWidth", "1800"), ("screenHeight", "1169"),
                                  ("screenWidthWindowed", "1800"), ("screenHeightWindowed", "1169")] {
                #expect(RockstarLauncher.settingValue(name, in: text) == value)
            }
        }
    }

    /// Wine gives each Mac display its own adapter with one output, so the game's settings say which
    /// display to open on. Which display the player plays on is theirs, like the desktop size: it
    /// doesn't make the rest of the settings untested.
    @Test func opensOnTheDisplayItsAdapterAndOutputName() throws {
        try withTempDir { prefix in
            try RockstarLauncher.ensureDX12(prefix: prefix)
            let desktop = (width: 2560, height: 1440)
            let display = (adapter: 1, output: 0)

            #expect(try RockstarLauncher.fitWindow(prefix: prefix, desktop: desktop, display: display, anyScreenType: true))
            let text = try String(contentsOf: RockstarLauncher.rdr2Settings(prefix: prefix), encoding: .utf8)
            #expect(RockstarLauncher.settingValue("adapterIndex", in: text) == "1")
            #expect(RockstarLauncher.settingValue("outputIndex", in: text) == "0")
            #expect(RockstarLauncher.settingValue("screenWidth", in: text) == "2560")
            #expect(RockstarLauncher.settingValue("screenHeightWindowed", in: text) == "1440")
            #expect(RockstarLauncher.hasTestedSettings(prefix: prefix))
            #expect(try RockstarLauncher.fitWindow(prefix: prefix, desktop: desktop, display: display, anyScreenType: true) == false,
                    "nothing to do the second time")

            // Back to the main display.
            #expect(try RockstarLauncher.fitWindow(prefix: prefix, desktop: desktop, display: (adapter: 0, output: 0), anyScreenType: true))
            #expect(RockstarLauncher.settingValue("adapterIndex", in: try String(contentsOf: RockstarLauncher.rdr2Settings(prefix: prefix), encoding: .utf8)) == "0")
        }
    }

    /// A Fullscreen game re-pins itself to its configured output: the display has to be written
    /// even when its screen type means the resolution must stay as the player set it.
    @Test func writesTheDisplayForFullscreenToo() throws {
        try withTempDir { prefix in
            try RockstarLauncher.ensureDX12(prefix: prefix)
            let file = RockstarLauncher.rdr2Settings(prefix: prefix)
            var settings = try String(contentsOf: file, encoding: .utf8)
            let windowed = try #require(settings.range(of: "<windowed value=\"[^\"]*\" />", options: .regularExpression))
            settings.replaceSubrange(windowed, with: "<windowed value=\"0\" />")
            try file.write(settings)
            let width = RockstarLauncher.settingValue("screenWidth", in: settings)

            let desktop = (width: 1920, height: 1080)
            #expect(try RockstarLauncher.fitWindow(prefix: prefix, desktop: desktop, display: (adapter: 1, output: 0)))
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(RockstarLauncher.settingValue("adapterIndex", in: text) == "1")
            #expect(RockstarLauncher.settingValue("outputIndex", in: text) == "0")
            #expect(RockstarLauncher.settingValue("screenWidth", in: text) == width, "a fullscreen resolution is the player's")
            #expect(try RockstarLauncher.fitWindow(prefix: prefix, desktop: desktop, display: (adapter: 1, output: 0)) == false)
        }
    }

    @Test func seesALauncherThatLostItsService() throws {
        try withTempDir { prefix in
            let log = RockstarLauncher.launcherLog(prefix: prefix)
            let launch = Date()
            #expect(!RockstarLauncher.hasLostService(prefix: prefix, since: launch), "no launcher yet")

            // As logged on 2026-10-31: the service answered.
            try log.write("""
                [2026-10-31 02:11:47.096] [DISPLAY] [Main ] [svc] Connected to service (976 -> 1164)
                [2026-10-31 02:11:47.463] [DISPLAY] [bgsvc] [svc] Handshake received from service.
                """)
            #expect(!RockstarLauncher.hasLostService(prefix: prefix, since: launch.addingTimeInterval(-60)))

            // On 2026-10-30: it didn't, and the launcher never started the game.
            try log.write("""
                [2026-10-30 23:02:32.877] [DISPLAY] [Main ] [svc] Connected to service (964 -> 1148)
                [2026-10-30 23:02:33.389] [WARNING] [Main ] [svc] Handshake with service timed out. Setting message protocol to version 0.
                """)
            #expect(RockstarLauncher.hasLostService(prefix: prefix, since: launch.addingTimeInterval(-60)))
            #expect(!RockstarLauncher.hasLostService(prefix: prefix, since: launch.addingTimeInterval(60)),
                    "an earlier launcher's log, before this launch's launcher starts")
        }
    }

    /// `PlayRDR2.exe` only starts Rockstar's launcher, and runs on after the game while the launcher
    /// closes: it isn't the game running.
    @Test func tellsTheLauncherStarterFromTheGame() throws {
        try withTempDir { root in
            let game = try root.appending(path: "steamapps/common/Red Dead Redemption 2").makeDirectory()
            let folder = #"c:\program files (x86)\steam\steamapps\common\red dead redemption 2\"#
            #expect(!RockstarLauncher.isBootstrapper(folder + "playrdr2.exe", installFolder: game), "no Rockstar launcher installer")
            try game.appending(path: "Redistributables/Rockstar-Games-Launcher.exe").write("installer")
            #expect(RockstarLauncher.isBootstrapper(folder + "playrdr2.exe", installFolder: game))
            #expect(!RockstarLauncher.isBootstrapper(folder + "rdr2.exe", installFolder: game))
            #expect(!RockstarLauncher.isBootstrapper(folder + #"tools\player.exe"#, installFolder: game))
            #expect(!RockstarLauncher.isBootstrapper(#"c:\program files\rockstar games\launcher\launcher.exe"#, installFolder: game))
        }
    }

    /// A launch asks on every wake: only what the launcher wrote since is read, a line cut between
    /// two reads still counts, and a new log (the launcher started again) is read from its start.
    @Test func readsTheLauncherLogAsItGrows() throws {
        try withTempDir { prefix in
            let log = RockstarLauncher.launcherLog(prefix: prefix)
            var watch = RockstarLauncher.LostServiceWatch(prefix: prefix, since: Date().addingTimeInterval(-60))
            try log.write("[2026-10-30 23:02:32.877] [DISPLAY] [Main ] [svc] Connected to service (964 -> 1148)\n[WARNING] Handshake with ser")
            let beforeTheLine = watch.update()
            #expect(!beforeTheLine)
            let handle = try FileHandle(forWritingTo: log)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data("vice timed out. Setting message protocol to version 0.\n".utf8))
            try handle.close()
            let cutLine = watch.update()
            #expect(cutLine, "a line cut between two reads")

            var fresh = RockstarLauncher.LostServiceWatch(prefix: prefix, since: Date().addingTimeInterval(-60))
            try log.write(String(repeating: "[DISPLAY] Connected to service\n", count: 20))
            let longLog = fresh.update()
            #expect(!longLog)
            try log.write("Handshake with service timed out\n")
            let newLog = fresh.update()
            #expect(newLog, "a shorter, new log")
        }
    }

    @Test func restoreKeepsTheLinesAboutThisMac() throws {
        try withTempDir { prefix in
            let file = RockstarLauncher.rdr2Settings(prefix: prefix)
            // What the game wrote on 2026-10-31, with its line endings: without the GPU's name, it
            // took the restored settings for a new GPU's and replaced them.
            let game = ["<rage__fwuiSystemSettingsCollection>", "  <video>",
                        "    <screenHeightWindowed value=\"720\" />", "    <refreshRateIndex value=\"1\" />",
                        "    <refreshRateNumerator value=\"120000\" />", "    <refreshRateDenominator value=\"1000\" />",
                        "    <windowed value=\"0\" />", "  </video>",
                        "  <videoCardDescription>AMD Compatibility Mode</videoCardDescription>",
                        "</rage__fwuiSystemSettingsCollection>", ""].joined(separator: "\r\n")
            try file.write(game)

            try RockstarLauncher.restoreTestedSettings(prefix: prefix, desktop: nil)
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(text.contains("""
                        <screenHeightWindowed value="982" />
                        <refreshRateIndex value="1" />
                        <refreshRateNumerator value="120000" />
                        <refreshRateDenominator value="1000" />
                        <windowed value="2" />
                    """))
            #expect(text.hasSuffix("""
                      </video>
                      <videoCardDescription>AMD Compatibility Mode</videoCardDescription>
                    </rage__fwuiSystemSettingsCollection>
                    """ + "\n"))
            #expect(!text.contains("\r"))
            #expect(RockstarLauncher.withMachineLines(of: game, in: text) == text, "once is enough")

            // Restored, there's nothing left to restore: the lines about this Mac and its desktop's
            // size don't count, any other change does.
            #expect(RockstarLauncher.hasTestedSettings(prefix: prefix))
            try RockstarLauncher.fitWindow(prefix: prefix, desktop: (width: 1800, height: 1169))
            #expect(RockstarLauncher.hasTestedSettings(prefix: prefix))
            #expect(!RockstarLauncher.isTested(text.replacingOccurrences(of: "<shadowQuality>kSettingLevel_High", with: "<shadowQuality>kSettingLevel_Low")))
            #expect(!RockstarLauncher.isTested(text.replacingOccurrences(of: "<dlssIndex value=\"3\" />", with: "<dlssIndex value=\"0\" />")))
            #expect(!RockstarLauncher.isTested(game), "the game's own defaults")
        }
    }

    @Test func restoresRDR2sTestedSettingsAfterSafeMode() throws {
        try withTempDir { prefix in
            let file = RockstarLauncher.rdr2Settings(prefix: prefix)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            // What the game wrote in Safe Mode (2026-10-14): Windowed Borderless, 1147×745, all Low.
            let safeMode = ["<rage__fwuiSystemSettingsCollection>", "  <graphics>",
                            "    <textureQuality>kSettingLevel_Low</textureQuality>", "  </graphics>", "  <video>",
                            "    <screenWidth value=\"1147\" />", "    <screenHeight value=\"745\" />",
                            "    <windowed value=\"2\" />", "  </video>", "</rage__fwuiSystemSettingsCollection>"]
                .joined(separator: "\n")
            try safeMode.write(to: file, atomically: true, encoding: .utf8)

            try RockstarLauncher.restoreTestedSettings(prefix: prefix, desktop: (width: 1800, height: 1169))
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(text == RockstarLauncher.rdr2TestedSettings
                .replacingOccurrences(of: "1512", with: "1800").replacingOccurrences(of: "982", with: "1169"))
            #expect(RockstarLauncher.settingValue("windowed", in: text) == RockstarLauncher.borderless)
            #expect(try String(contentsOf: file.appendingPathExtension("bak"), encoding: .utf8) == safeMode,
                    "the replaced settings are kept")

            // Again: the backup is the settings just replaced. Without settings or a display, the
            // tested ones as they are.
            try RockstarLauncher.restoreTestedSettings(prefix: prefix, desktop: nil)
            #expect(try String(contentsOf: file.appendingPathExtension("bak"), encoding: .utf8) == text)
            #expect(try String(contentsOf: file, encoding: .utf8) == RockstarLauncher.rdr2TestedSettings)
            try FileManager.default.removeItem(at: file.deletingLastPathComponent())
            try RockstarLauncher.restoreTestedSettings(prefix: prefix, desktop: nil)
            #expect(try String(contentsOf: file, encoding: .utf8) == RockstarLauncher.rdr2TestedSettings)
        }
    }

    @Test func noticesARuntimeWithoutTheSocialClubPatch() throws {
        try withTempDir { root in
            let engine = Engine(id: "winecx-test", root: root, architecture: .x86_64)
            let kernelbase = root.appending(path: "lib/wine/x86_64-windows/kernelbase.dll")
            try kernelbase.write(Data("MZ...Social Club browser process: %s\n...".utf8))
            #expect(RockstarLauncher.hasSocialClubPatch(engine: engine))
            try kernelbase.write(Data("MZ...".utf8))
            #expect(RockstarLauncher.hasSocialClubPatch(engine: engine) == false)
        }
    }
}
