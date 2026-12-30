import Foundation
import NeatMacCore
import Testing

@Suite("NeatMacCore Tests")
struct NeatMacCoreTests {

    private func makeTempDir() throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("NeatMacTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    private func createMockApp(
        in directory: URL,
        folderName: String,
        bundleID: String,
        displayName: String,
        version: String = "1.2.0"
    ) throws -> URL {
        let appURL = directory.appendingPathComponent(folderName, isDirectory: true)
        let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contentsURL, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "CFBundleIdentifier": bundleID,
            "CFBundleDisplayName": displayName,
            "CFBundleName": displayName,
            "CFBundleShortVersionString": version,
            "CFBundleExecutable": displayName.replacingOccurrences(of: " ", with: "")
        ]
        let plistURL = contentsURL.appendingPathComponent("Info.plist")
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: plistURL)

        let payloadURL = contentsURL.appendingPathComponent("payload.bin")
        try Data(repeating: 0xAB, count: 4096).write(to: payloadURL)
        return appURL
    }

    private func writeFile(_ url: URL, size: Int = 1024) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x42, count: size).write(to: url)
    }

    @Test("SafetyPolicy protects Apple, system paths, core user data, and running apps")
    func testSafetyPolicy() throws {
        let tempHome = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempHome) }

        let policy = SafetyPolicy(homeDirectory: tempHome)

        #expect(policy.isSystemManagedPath(URL(fileURLWithPath: "/Library/LaunchDaemons/com.example.plist")))
        #expect(policy.isSystemManagedPath(URL(fileURLWithPath: "/System/Applications/Safari.app")))
        #expect(policy.isProtectedCoreUserPath(tempHome.appendingPathComponent("Documents")))
        #expect(policy.isProtectedCoreUserPath(tempHome.appendingPathComponent("Library/Keychains/login.keychain-db")))
        #expect(policy.isProtectedIdentifier("com.apple.Safari"))
        #expect(policy.isProtectedIdentifier("group.com.apple.notes"))
        #expect(!policy.isProtectedIdentifier("com.acme.widget"))

        let runningCache = tempHome.appendingPathComponent("Library/Caches/com.acme.running")
        try writeFile(runningCache.appendingPathComponent("cache.db"))
        let runningCheck = policy.canAutomaticallyDelete(runningCache, runningBundleIDs: ["com.acme.running"])
        #expect(!runningCheck.allowed)
    }

    @Test("AppDiscoveryService & AppAssociationScanner find user and system-manual files")
    func testAppAssociationScanning() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let fakeHome = root.appendingPathComponent("Home", isDirectory: true)
        let appsDir = fakeHome.appendingPathComponent("Applications", isDirectory: true)
        let fakeSystemLib = root.appendingPathComponent("SystemLibrary", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)

        let appURL = try createMockApp(
            in: appsDir,
            folderName: "AcmeNote.app",
            bundleID: "com.acme.note",
            displayName: "AcmeNote"
        )

        // User associated files
        let userLib = fakeHome.appendingPathComponent("Library", isDirectory: true)
        try writeFile(userLib.appendingPathComponent("Application Support/AcmeNote/data.sqlite"), size: 2048)
        try writeFile(userLib.appendingPathComponent("Caches/com.acme.note/cache.bin"), size: 1024)
        try writeFile(userLib.appendingPathComponent("Preferences/com.acme.note.plist"), size: 512)
        try writeFile(userLib.appendingPathComponent("Containers/com.acme.note/Data/file.txt"), size: 512)
        try writeFile(userLib.appendingPathComponent("Group Containers/ABCD123456.com.acme.note/shared.db"), size: 512)
        try writeFile(userLib.appendingPathComponent("Saved Application State/com.acme.note.savedState/window.plist"), size: 256)
        try writeFile(userLib.appendingPathComponent("Logs/AcmeNote/app.log"), size: 256)
        try writeFile(userLib.appendingPathComponent("LaunchAgents/com.acme.note.agent.plist"), size: 256)
        try writeFile(userLib.appendingPathComponent("HTTPStorages/com.acme.note/http.db"), size: 256)
        try writeFile(userLib.appendingPathComponent("WebKit/com.acme.note/wk.db"), size: 256)
        try writeFile(userLib.appendingPathComponent("Application Scripts/com.acme.note/script.scpt"), size: 256)

        // Unrelated Apple & other app files (must NOT match)
        try writeFile(userLib.appendingPathComponent("Caches/com.apple.Safari/cache.db"), size: 512)
        try writeFile(userLib.appendingPathComponent("Caches/com.other.app/cache.db"), size: 512)

        // System-level LaunchDaemon (must be marked requiresManualAction == true)
        try writeFile(fakeSystemLib.appendingPathComponent("LaunchDaemons/com.acme.note.helper.plist"), size: 256)

        let policy = SafetyPolicy(
            homeDirectory: fakeHome,
            darwinUserCacheDirectory: nil,
            darwinUserTempDirectory: nil
        )
        let discovery = AppDiscoveryService(searchDirectories: [appsDir], safetyPolicy: policy)
        let apps = discovery.discoverInstalledApps()
        #expect(apps.count == 1)
        #expect(apps.first?.bundleIdentifier == "com.acme.note")

        let scanner = AppAssociationScanner(
            homeDirectory: fakeHome,
            systemLibraryDirectory: fakeSystemLib,
            safetyPolicy: policy
        )
        let report = scanner.scan(app: apps[0])

        // 1 app bundle + 11 user locations = 12 removable items
        #expect(report.removableItems.count == 12)
        #expect(report.manualItems.count == 1)
        #expect(report.manualItems.first?.category == .systemManual)
        #expect(report.manualItems.first?.isSelectedByDefault == false)
        #expect(report.items.contains { $0.url == appURL })
        #expect(!report.items.contains { $0.name.contains("com.apple.Safari") })
        #expect(!report.items.contains { $0.name.contains("com.other.app") })
    }

    @Test("LeftoverScanner detects orphans and respects installed apps, Apple protection, and exclusions")
    func testLeftoverScanner() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let fakeHome = root.appendingPathComponent("Home", isDirectory: true)
        let userLib = fakeHome.appendingPathComponent("Library", isDirectory: true)

        // Orphan files from uninstalled app "com.ghost.editor"
        try writeFile(userLib.appendingPathComponent("Caches/com.ghost.editor/cache.dat"), size: 2048)
        try writeFile(userLib.appendingPathComponent("Preferences/com.ghost.editor.plist"), size: 512)
        try writeFile(userLib.appendingPathComponent("Saved Application State/com.ghost.editor.savedState/state"), size: 256)

        // Installed app files (must NOT be flagged)
        try writeFile(userLib.appendingPathComponent("Caches/com.installed.app/cache.dat"), size: 1024)

        // Apple files (must NOT be flagged)
        try writeFile(userLib.appendingPathComponent("Caches/com.apple.finder/cache.dat"), size: 1024)

        // Excluded orphan (must NOT be flagged)
        try writeFile(userLib.appendingPathComponent("Caches/com.excluded.tool/cache.dat"), size: 1024)

        let exclusions = ExclusionStore(fileURL: root.appendingPathComponent("exclusions.json"))
        exclusions.add(kind: .bundleIdentifier, value: "com.excluded.tool", note: "Keep")

        let installed = [
            InstalledApp(
                name: "InstalledApp",
                bundleIdentifier: "com.installed.app",
                version: "1.0",
                url: root.appendingPathComponent("InstalledApp.app"),
                bundleSize: 1000,
                isSystemApp: false,
                isRunning: false
            )
        ]

        let scanner = LeftoverScanner(
            homeDirectory: fakeHome,
            safetyPolicy: SafetyPolicy(homeDirectory: fakeHome, darwinUserCacheDirectory: nil, darwinUserTempDirectory: nil)
        )
        let groups = scanner.scan(installedApps: installed, exclusions: exclusions)

        #expect(groups.count == 1)
        #expect(groups.first?.sourceIdentifier == "com.ghost.editor")
        #expect(groups.first?.items.count == 3)
    }

    @Test("SystemJunkScanner categorizes caches, logs, trash, and developer junk cleanly")
    func testSystemJunkScanner() throws {
        let fakeHome = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: fakeHome) }

        let lib = fakeHome.appendingPathComponent("Library", isDirectory: true)
        try writeFile(lib.appendingPathComponent("Caches/com.thirdparty.cache/data.bin"), size: 4096)
        try writeFile(lib.appendingPathComponent("Caches/org.swift.swiftpm/manifest.db"), size: 2048)
        try writeFile(lib.appendingPathComponent("Logs/ThirdPartyApp/app.log"), size: 1024)
        try writeFile(fakeHome.appendingPathComponent(".Trash/old_file.txt"), size: 512)
        try writeFile(lib.appendingPathComponent("Developer/Xcode/DerivedData/MyApp-abc/build.o"), size: 8192)
        try writeFile(lib.appendingPathComponent("Developer/CoreSimulator/Caches/dyld/cache.bin"), size: 2048)

        let scanner = SystemJunkScanner(homeDirectory: fakeHome)
        let groups = scanner.scanAll()

        let cachesGroup = groups.first { $0.category == .userCaches }
        let logsGroup = groups.first { $0.category == .userLogs }
        let trashGroup = groups.first { $0.category == .trash }
        let devGroup = groups.first { $0.category == .developerJunk }

        #expect(cachesGroup?.items.count == 1) // SwiftPM excluded from userCaches
        #expect(logsGroup?.items.count == 1)
        #expect(trashGroup?.items.count == 1)
        #expect(trashGroup?.items.first?.requiresPermanentDelete == true)
        #expect(devGroup?.items.count == 3) // DerivedData + CoreSimulator + SwiftPM
    }

    @Test("DeletionEngine enforces SafetyPolicy and ExclusionStore during deletion")
    func testDeletionEngine() throws {
        let fakeHome = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: fakeHome) }

        let removable = fakeHome.appendingPathComponent("Library/Caches/com.test.removable/file.tmp")
        let excluded = fakeHome.appendingPathComponent("Library/Caches/com.test.excluded/file.tmp")
        try writeFile(removable, size: 1024)
        try writeFile(excluded, size: 1024)

        let exclusions = ExclusionStore(fileURL: fakeHome.appendingPathComponent("exclusions.json"))
        exclusions.add(kind: .path, value: excluded.deletingLastPathComponent().path)

        let engine = DeletionEngine(safetyPolicy: SafetyPolicy(homeDirectory: fakeHome))
        let summary = engine.delete(
            urls: [
                removable.deletingLastPathComponent(),
                excluded.deletingLastPathComponent(),
                URL(fileURLWithPath: "/Library/Preferences")
            ],
            mode: .permanentDelete,
            exclusions: exclusions
        )

        #expect(summary.succeededURLs.count == 1)
        #expect(!FileManager.default.fileExists(atPath: removable.path))
        #expect(FileManager.default.fileExists(atPath: excluded.path))
        #expect(summary.failures.count == 1)
        #expect(summary.skippedManualURLs.count == 1)
    }

    @Test("AppAssociationScanner finds JetBrains nested versioned folders, product-code plists, and Darwin user caches")
    func testIntelliJIDEAUninstallAssociationScanning() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let fakeHome = root.appendingPathComponent("Home", isDirectory: true)
        let appsDir = fakeHome.appendingPathComponent("Applications", isDirectory: true)
        let darwinCacheDir = root.appendingPathComponent("DarwinCacheC", isDirectory: true)
        let fakeSystemLib = root.appendingPathComponent("SystemLibrary", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)

        _ = try createMockApp(
            in: appsDir,
            folderName: "IntelliJ IDEA.app",
            bundleID: "com.jetbrains.intellij",
            displayName: "IntelliJ IDEA"
        )

        let userLib = fakeHome.appendingPathComponent("Library", isDirectory: true)
        try writeFile(userLib.appendingPathComponent("Application Support/JetBrains/IntelliJIdea2026.1/options/ide.xml"), size: 4096)
        try writeFile(userLib.appendingPathComponent("Caches/JetBrains/IntelliJIdea2026.1/caches/index.dat"), size: 8192)
        try writeFile(userLib.appendingPathComponent("Logs/JetBrains/IntelliJIdea2026.1/idea.log"), size: 1024)
        try writeFile(userLib.appendingPathComponent("Preferences/jetbrains.iu.csat.plist"), size: 512)
        try writeFile(darwinCacheDir.appendingPathComponent("com.jetbrains.intellij/cache.bin"), size: 2048)

        // Sibling JetBrains product that must NOT be matched when uninstalling IntelliJ IDEA
        try writeFile(userLib.appendingPathComponent("Application Support/JetBrains/PyCharm2026.1/options/ide.xml"), size: 4096)
        try writeFile(userLib.appendingPathComponent("Preferences/jetbrains.py.csat.plist"), size: 512)

        let policy = SafetyPolicy(
            homeDirectory: fakeHome,
            darwinUserCacheDirectory: darwinCacheDir,
            darwinUserTempDirectory: nil
        )
        let discovery = AppDiscoveryService(searchDirectories: [appsDir], safetyPolicy: policy)
        let apps = discovery.discoverInstalledApps()
        #expect(apps.count == 1)

        let scanner = AppAssociationScanner(
            homeDirectory: fakeHome,
            systemLibraryDirectory: fakeSystemLib,
            safetyPolicy: policy
        )
        let report = scanner.scan(app: apps[0])

        // 1 .app + 3 nested JetBrains folders + 1 jetbrains.iu.csat.plist + 1 Darwin cache = 6 removable items
        #expect(report.removableItems.count == 6)
        #expect(report.removableItems.contains { $0.url.path.hasSuffix("Application Support/JetBrains/IntelliJIdea2026.1") })
        #expect(report.removableItems.contains { $0.url.path.hasSuffix("Caches/JetBrains/IntelliJIdea2026.1") })
        #expect(report.removableItems.contains { $0.url.path.hasSuffix("Logs/JetBrains/IntelliJIdea2026.1") })
        #expect(report.removableItems.contains { $0.name == "jetbrains.iu.csat.plist" })
        #expect(report.removableItems.contains { $0.name == "com.jetbrains.intellij" })
        #expect(!report.items.contains { $0.name.contains("PyCharm") || $0.name == "jetbrains.py.csat.plist" })
    }

    @Test("LeftoverScanner detects uninstalled IntelliJ IDEA vendor folders, plists, and Darwin caches while keeping PyCharm")
    func testIntelliJIDEALeftoverDetection() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let fakeHome = root.appendingPathComponent("Home", isDirectory: true)
        let darwinCacheDir = root.appendingPathComponent("DarwinCacheC", isDirectory: true)
        let userLib = fakeHome.appendingPathComponent("Library", isDirectory: true)

        // Uninstalled IntelliJ IDEA leftovers
        try writeFile(userLib.appendingPathComponent("Application Support/JetBrains/IntelliJIdea2026.1/data.bin"), size: 4096)
        try writeFile(userLib.appendingPathComponent("Caches/JetBrains/IntelliJIdea2026.1/cache.bin"), size: 8192)
        try writeFile(userLib.appendingPathComponent("Logs/JetBrains/IntelliJIdea2026.1/idea.log"), size: 1024)
        try writeFile(userLib.appendingPathComponent("Preferences/jetbrains.iu.csat.plist"), size: 512)
        try writeFile(darwinCacheDir.appendingPathComponent("com.jetbrains.intellij/tmp.bin"), size: 2048)

        // Installed PyCharm files (must NOT be flagged)
        try writeFile(userLib.appendingPathComponent("Application Support/JetBrains/PyCharm2026.1/data.bin"), size: 4096)
        try writeFile(userLib.appendingPathComponent("Preferences/jetbrains.py.csat.plist"), size: 512)
        // Shared JetBrains folder (must NOT be flagged)
        try writeFile(userLib.appendingPathComponent("Application Support/JetBrains/consentOptions/accepted"), size: 128)

        let installedPyCharm = InstalledApp(
            name: "PyCharm",
            bundleIdentifier: "com.jetbrains.pycharm",
            version: "2026.1",
            url: root.appendingPathComponent("PyCharm.app"),
            bundleSize: 1000,
            isSystemApp: false,
            isRunning: false
        )

        let policy = SafetyPolicy(
            homeDirectory: fakeHome,
            darwinUserCacheDirectory: darwinCacheDir,
            darwinUserTempDirectory: nil
        )
        let scanner = LeftoverScanner(homeDirectory: fakeHome, safetyPolicy: policy)
        let groups = scanner.scan(installedApps: [installedPyCharm])

        #expect(groups.count == 1)
        #expect(groups.first?.sourceIdentifier == "com.jetbrains.intellij")
        #expect(groups.first?.items.count == 5)
    }

    @Test("TrashAppMonitor detects trashed app leftovers and respects suppression")
    func testTrashAppMonitor() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let fakeHome = root.appendingPathComponent("Home", isDirectory: true)
        let appsDir = fakeHome.appendingPathComponent("Applications", isDirectory: true)
        let trashDir = fakeHome.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)

        let appURL = try createMockApp(
            in: appsDir,
            folderName: "SampleTool.app",
            bundleID: "com.sample.tool",
            displayName: "SampleTool"
        )
        let leftover = fakeHome.appendingPathComponent("Library/Caches/com.sample.tool/data.bin")
        try writeFile(leftover, size: 4096)

        let policy = SafetyPolicy(homeDirectory: fakeHome, darwinUserCacheDirectory: nil, darwinUserTempDirectory: nil)
        let monitor = TrashAppMonitor(
            watchedAppDirectories: [appsDir],
            trashDirectory: trashDir,
            safetyPolicy: policy
        )
        monitor.refreshBaseline()

        // Simulate user dragging SampleTool.app to Trash in Finder
        let trashedURL = trashDir.appendingPathComponent("SampleTool.app", isDirectory: true)
        try FileManager.default.moveItem(at: appURL, to: trashedURL)

        let alert = monitor.evaluateChangesNow()
        #expect(alert != nil)
        #expect(alert?.entries.count == 1)
        #expect(alert?.entries.first?.app.bundleIdentifier == "com.sample.tool")
        #expect(alert?.entries.first?.removableItems.count == 1)
    }

    @Test("SafetyPolicy.canDeleteWithAdminPrivilege allows third-party system files while strictly protecting Apple & core user data")
    func testAdminPrivilegeBoundaries() throws {
        let fakeHome = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: fakeHome) }

        let policy = SafetyPolicy(homeDirectory: fakeHome, darwinUserCacheDirectory: nil, darwinUserTempDirectory: nil)

        #expect(policy.canDeleteWithAdminPrivilege(URL(fileURLWithPath: "/Library/LaunchDaemons/com.acme.helper.plist")).allowed)
        #expect(policy.canDeleteWithAdminPrivilege(fakeHome.appendingPathComponent("Library/Containers/com.acme.app")).allowed)

        // Must remain strictly blocked even with admin privilege
        #expect(!policy.canDeleteWithAdminPrivilege(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")).allowed)
        #expect(!policy.canDeleteWithAdminPrivilege(URL(fileURLWithPath: "/Library/Preferences/com.apple.finder.plist")).allowed)
        #expect(!policy.canDeleteWithAdminPrivilege(fakeHome.appendingPathComponent("Documents")).allowed)
        #expect(!policy.canDeleteWithAdminPrivilege(fakeHome.appendingPathComponent("Library/Keychains/login.keychain-db")).allowed)
    }

    @Test("LargeFileScanner finds large personal files while excluding .app bundles, Library, Trash, and small files")
    func testLargeFileScanner() throws {
        let fakeHome = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: fakeHome) }

        // Large personal files (should be found)
        try writeFile(fakeHome.appendingPathComponent("Downloads/installer.dmg"), size: 200_000)
        try writeFile(fakeHome.appendingPathComponent("Movies/demo.mp4"), size: 150_000)

        // Small file below threshold (should be skipped)
        try writeFile(fakeHome.appendingPathComponent("Downloads/readme.txt"), size: 2_000)

        // Huge file inside .app bundle (must be skipped!)
        try writeFile(fakeHome.appendingPathComponent("Downloads/SomeApp.app/Contents/MacOS/binary"), size: 300_000)

        // Huge file inside ~/Library and ~/.Trash (must be skipped!)
        try writeFile(fakeHome.appendingPathComponent("Library/Application Support/Foo/big.db"), size: 300_000)
        try writeFile(fakeHome.appendingPathComponent(".Trash/old.iso"), size: 300_000)

        // Excluded large file (must be skipped!)
        let excludedURL = fakeHome.appendingPathComponent("Documents/keep.zip")
        try writeFile(excludedURL, size: 250_000)
        let exclusions = ExclusionStore(fileURL: fakeHome.appendingPathComponent("exclusions.json"))
        exclusions.add(kind: .path, value: excludedURL.path)

        let policy = SafetyPolicy(homeDirectory: fakeHome, darwinUserCacheDirectory: nil, darwinUserTempDirectory: nil)
        let scanner = LargeFileScanner(homeDirectory: fakeHome, safetyPolicy: policy)
        let results = scanner.scan(rootDirectory: fakeHome, minimumBytes: 100_000, exclusions: exclusions)

        #expect(results.count == 2)
        #expect(results[0].name == "installer.dmg")
        #expect(results[0].category == .archive)
        #expect(results[1].name == "demo.mp4")
        #expect(results[1].category == .video)
    }

    @Test("LeftoverScanner protects sibling vendor caches and embedded helpers of installed apps like WaifuX")
    func testWaifuXLeftoverProtection() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let fakeHome = root.appendingPathComponent("Home", isDirectory: true)
        let appsDir = fakeHome.appendingPathComponent("Applications", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)

        let waifuURL = try createMockApp(
            in: appsDir,
            folderName: "WaifuX.app",
            bundleID: "com.waifux.app",
            displayName: "WaifuX"
        )
        // Embedded helper with its own bundle ID
        _ = try createMockApp(
            in: waifuURL.appendingPathComponent("Contents/Helpers", isDirectory: true),
            folderName: "WaifuXHelper.app",
            bundleID: "com.waifux.customhelper",
            displayName: "WaifuXHelper"
        )

        let userLib = fakeHome.appendingPathComponent("Library", isDirectory: true)
        try writeFile(userLib.appendingPathComponent("Caches/com.waifux.wallpaperengine/baked.mp4"), size: 8192)
        try writeFile(userLib.appendingPathComponent("Caches/com.waifux.customhelper/state.bin"), size: 2048)

        let policy = SafetyPolicy(homeDirectory: fakeHome, darwinUserCacheDirectory: nil, darwinUserTempDirectory: nil)
        let discovery = AppDiscoveryService(searchDirectories: [appsDir], safetyPolicy: policy)
        let installed = discovery.discoverInstalledApps(includeSize: false)

        let scanner = LeftoverScanner(homeDirectory: fakeHome, safetyPolicy: policy)
        let groups = scanner.scan(installedApps: installed)

        #expect(groups.isEmpty)
    }

    @Test("UpdateChecker compares semantic versions and parses GitHub release JSON")
    func testUpdateChecker() throws {
        #expect(UpdateChecker.isNewer(remoteVersion: "1.0.1", than: "1.0.0"))
        #expect(UpdateChecker.isNewer(remoteVersion: "v1.2.0", than: "1.1.9"))
        #expect(!UpdateChecker.isNewer(remoteVersion: "v1.0.0", than: "1.0.0"))
        #expect(!UpdateChecker.isNewer(remoteVersion: "0.9.9", than: "1.0.0"))

        let json = """
        {
          "tag_name": "v1.1.0",
          "name": "NeatMac v1.1.0",
          "body": "Added auto-update support.",
          "html_url": "https://github.com/bevelic/NeatMac/releases/tag/v1.1.0",
          "published_at": "2026-12-17T02:00:00Z",
          "draft": false,
          "assets": [
            { "name": "NeatMac-v1.1.0-arm64.zip", "browser_download_url": "https://example.com/NeatMac.zip" },
            { "name": "NeatMac-v1.1.0-arm64.dmg", "browser_download_url": "https://example.com/NeatMac.dmg" }
          ]
        }
        """.data(using: .utf8)!

        let checker = UpdateChecker(repository: "bevelic/NeatMac")
        let outcome = checker.parseReleaseJSON(data: json, currentVersion: "1.0.0")
        if case .updateAvailable(let info) = outcome {
            #expect(info.version == "1.1.0")
            #expect(info.dmgDownloadURL?.absoluteString == "https://example.com/NeatMac.dmg")
            #expect(info.preferredDownloadURL.absoluteString == "https://example.com/NeatMac.dmg")
        } else {
            Issue.record("Expected updateAvailable outcome")
        }

        let sameOutcome = checker.parseReleaseJSON(data: json, currentVersion: "1.1.0")
        if case .upToDate = sameOutcome {
            // ok
        } else {
            Issue.record("Expected upToDate outcome")
        }

        // Verify rate-limit-free web redirect tag extraction
        let redirectURL = URL(string: "https://github.com/bevelic/NeatMac/releases/tag/v1.7.5")!
        #expect(UpdateChecker.parseRedirectTag(from: redirectURL) == "v1.7.5")
        let nonTagURL = URL(string: "https://github.com/bevelic/NeatMac/releases")!
        #expect(UpdateChecker.parseRedirectTag(from: nonTagURL) == nil)
    }

    @Test("DuplicateFileScanner groups exact SHA-256 duplicates and ignores different same-size files")
    func testDuplicateFileScanner() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let identicalContent = Data(repeating: 0x5A, count: 150_000)
        var differentContent = Data(repeating: 0x5A, count: 150_000)
        differentContent[75_000] = 0xFF // same size, same head/tail, different middle!

        let f1 = root.appendingPathComponent("a/photo.bin")
        let f2 = root.appendingPathComponent("b/photo_copy.bin")
        let f3 = root.appendingPathComponent("c/different_middle.bin")
        try FileManager.default.createDirectory(at: f1.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: f2.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: f3.deletingLastPathComponent(), withIntermediateDirectories: true)
        try identicalContent.write(to: f1)
        try identicalContent.write(to: f2)
        try differentContent.write(to: f3)

        let policy = SafetyPolicy(homeDirectory: root, darwinUserCacheDirectory: nil, darwinUserTempDirectory: nil)
        let scanner = DuplicateFileScanner(homeDirectory: root, safetyPolicy: policy)
        let groups = scanner.scan(directory: root, minimumBytes: 100_000)

        #expect(groups.count == 1)
        #expect(groups.first?.items.count == 2)
        #expect(groups.first?.reclaimableBytes == 150_000)
    }

    @Test("DeveloperCleanerScanner detects Xcode, Brew, Node caches, Rust target, and node_modules safely")
    func testDeveloperCleanerScanner() throws {
        let fakeHome = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: fakeHome) }

        try writeFile(fakeHome.appendingPathComponent("Library/Developer/Xcode/DerivedData/Demo/out.o"), size: 8192)
        try writeFile(fakeHome.appendingPathComponent("Library/Caches/Homebrew/pkg.tar.gz"), size: 4096)
        try writeFile(fakeHome.appendingPathComponent(".npm/_cacache/index"), size: 4096)

        // Real Rust project with Cargo.toml + >1MB target
        try writeFile(fakeHome.appendingPathComponent("Projects/my-rust/Cargo.toml"), size: 128)
        try writeFile(fakeHome.appendingPathComponent("Projects/my-rust/target/debug/bin"), size: 1_200_000)

        // Random folder named target WITHOUT Cargo.toml (must be ignored!)
        try writeFile(fakeHome.appendingPathComponent("Projects/non-rust/target/data.bin"), size: 1_200_000)

        // Real Node project with package.json + >1MB node_modules
        try writeFile(fakeHome.appendingPathComponent("Projects/my-web/package.json"), size: 128)
        try writeFile(fakeHome.appendingPathComponent("Projects/my-web/node_modules/pkg/index.js"), size: 1_200_000)

        let policy = SafetyPolicy(homeDirectory: fakeHome, darwinUserCacheDirectory: nil, darwinUserTempDirectory: nil)
        let scanner = DeveloperCleanerScanner(homeDirectory: fakeHome, safetyPolicy: policy)
        let groups = scanner.scanAll()

        let xcode = groups.first { $0.category == .xcode }
        let brew = groups.first { $0.category == .homebrew }
        let nodeCaches = groups.first { $0.category == .nodeCaches }
        let rust = groups.first { $0.category == .rustTargets }
        let nodeMods = groups.first { $0.category == .nodeModules }

        #expect(xcode?.items.count == 1)
        #expect(brew?.items.count == 1)
        #expect(nodeCaches?.items.count == 1)
        #expect(rust?.items.count == 1)
        #expect(nodeMods?.items.count == 1)
    }

    @Test("SpaceExplorerScanner sizes and sorts children descending")
    func testSpaceExplorerScanner() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        try writeFile(root.appendingPathComponent("BigDir/data.bin"), size: 50_000)
        try writeFile(root.appendingPathComponent("SmallFile.txt"), size: 2_000)

        let scanner = SpaceExplorerScanner(safetyPolicy: SafetyPolicy(homeDirectory: root, darwinUserCacheDirectory: nil, darwinUserTempDirectory: nil))
        let entries = scanner.scan(directory: root)

        #expect(entries.count == 2)
        #expect(entries[0].name == "BigDir")
        #expect(entries[0].canDrillDown == true)
        #expect(entries[1].name == "SmallFile.txt")
        #expect(entries[1].canDrillDown == false)
    }

    @Test("PhotoIgnoredGroupsStore persists confirmed photo groups and restores cleanly")
    func testPhotoIgnoredGroupsStore() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let storageURL = root.appendingPathComponent("photo_ignored.json")
        let store = PhotoIgnoredGroupsStore(fileURL: storageURL)
        store.ignoreGroup(photoIDs: ["license_front", "license_back"], displayTitle: "IMG_4508 / IMG_4509")
        store.ignoreItem(id: "screenshot_1", displayName: "Screen Shot.png")

        // Reload from disk to verify persistence
        let reloaded = PhotoIgnoredGroupsStore(fileURL: storageURL)
        #expect(reloaded.isGroupIgnored(photoIDs: ["license_back", "license_front"]))
        #expect(!reloaded.isGroupIgnored(photoIDs: ["license_front", "other_photo"]))
        #expect(reloaded.isItemIgnored(id: "screenshot_1"))

        if let id = reloaded.allIgnoredGroups().first?.id {
            reloaded.removeIgnoredGroup(id: id)
        }
        #expect(!reloaded.isGroupIgnored(photoIDs: ["license_front", "license_back"]))
    }

    @Test("PackageUpdateManager parses Homebrew, npm, pip, and RubyGems outdated outputs & ignore store works")
    func testPackageUpdateParsersAndIgnoreStore() throws {
        let brewJSON = """
        {
          "formulae": [
            { "name": "ripgrep", "installed_versions": ["14.0.0"], "current_version": "14.1.1" }
          ],
          "casks": [
            { "name": "raycast", "installed_versions": ["1.80.0"], "current_version": "1.85.0" }
          ]
        }
        """.data(using: .utf8)!
        let brewItems = PackageUpdateManager.parseHomebrewOutdatedJSON(brewJSON)
        #expect(brewItems.count == 2)
        #expect(brewItems[0].isCask == true)
        #expect(brewItems[0].name == "raycast")
        #expect(brewItems[1].name == "ripgrep")

        let npmJSON = """
        {
          "typescript": { "current": "5.5.0", "latest": "5.7.2" }
        }
        """.data(using: .utf8)!
        let npmItems = PackageUpdateManager.parseNpmOutdatedJSON(npmJSON, ecosystem: .npm, kindLabel: "npm 全局包")
        #expect(npmItems.count == 1)
        #expect(npmItems[0].latestVersion == "5.7.2")

        let pipJSON = """
        [{"name": "requests", "version": "2.31.0", "latest_version": "2.32.3"}]
        """.data(using: .utf8)!
        let pipItems = PackageUpdateManager.parsePipOutdatedJSON(pipJSON)
        #expect(pipItems.count == 1)

        let gemItems = PackageUpdateManager.parseGemOutdatedOutput("bundler (2.5.10 < 2.6.2)\n")
        #expect(gemItems.count == 1)
        #expect(gemItems[0].name == "bundler")

        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let ignoreStore = IgnoredPackageUpdateStore(fileURL: root.appendingPathComponent("ignored_pkgs.json"))
        ignoreStore.ignore(brewItems[0])
        #expect(ignoreStore.isIgnored(brewItems[0]))
        #expect(!ignoreStore.isIgnored(brewItems[1]))
    }

    @Test("ProLicenseManager validates HMAC-signed keys, rejects invalid keys, tracks expiry, and deactivates cleanly")
    func testProLicenseManager() {
        let suiteName = "com.neatmac.tests.prolicense.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = ProLicenseManager(defaults: defaults)
        #expect(!manager.currentState().isActivated)

        let emptyAttempt = manager.activate(licenseKey: "   ")
        #expect(!emptyAttempt.succeeded)

        let fakeAttempt = manager.activate(licenseKey: "FAKE-KEY-12345")
        #expect(!fakeAttempt.succeeded)
        #expect(!manager.currentState().isActivated)

        let signedLifeKey = ProLicenseManager.generateKey(plan: .lifetime)
        let okAttempt = manager.activate(licenseKey: signedLifeKey)
        #expect(okAttempt.succeeded)
        #expect(okAttempt.state.isActivated)
        #expect(okAttempt.state.plan == .lifetime)
        #expect(okAttempt.state.expiresAt == nil)

        let signedMonthKey = ProLicenseManager.generateKey(plan: .month)
        let monthAttempt = manager.activate(licenseKey: signedMonthKey)
        #expect(monthAttempt.succeeded)
        #expect(monthAttempt.state.plan == .month)
        #expect(monthAttempt.state.expiresAt != nil)

        let expiredAttempt = manager.activate(
            licenseKey: signedMonthKey,
            serverActivatedAt: Date().addingTimeInterval(-60 * 86400),
            serverExpiresAt: Date().addingTimeInterval(-30 * 86400)
        )
        #expect(!expiredAttempt.succeeded)

        let deactivated = manager.deactivate()
        #expect(!deactivated.isActivated)
        #expect(deactivated.maskedKey == nil)
    }

    @Test("AlipayNowPayService device identity, entitlement expiry, and client cache work cleanly")
    func testAlipayNowPayService() {
        let h1 = DeviceIdentityProvider.hashBuyerID(raw: "test-mac-uuid-001")
        let h2 = DeviceIdentityProvider.hashBuyerID(raw: "test-mac-uuid-001")
        let h3 = DeviceIdentityProvider.hashBuyerID(raw: "test-mac-uuid-002")
        #expect(h1 == h2)
        #expect(h1 != h3)
        #expect(h1.hasPrefix("nm_mac_"))

        let lifetime = NowPayEntitlementState(
            decision: .allow,
            hasActivePro: true,
            activePlan: "lifetime",
            activeProductId: "np_d_life",
            validUntil: nil
        )
        #expect(lifetime.isCurrentlyValid)

        let futureISO = ISO8601DateFormatter().string(from: Date().addingTimeInterval(3600))
        let validDuration = NowPayEntitlementState(
            decision: .allow,
            hasActivePro: true,
            activePlan: "duration",
            activeProductId: "np_d_dur",
            validUntil: futureISO
        )
        #expect(validDuration.isCurrentlyValid)

        let pastISO = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3600))
        let expiredDuration = NowPayEntitlementState(
            decision: .allow,
            hasActivePro: true,
            activePlan: "duration",
            activeProductId: "np_d_dur",
            validUntil: pastISO
        )
        #expect(!expiredDuration.isCurrentlyValid)

        let suiteName = "com.neatmac.tests.nowpay.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let client = AlipayNowPayClient(defaults: defaults)
        #expect(client.serverBaseURL == AlipayNowPayClient.defaultBaseURL)
        client.serverBaseURL = "https://pay.bevelic.com/"
        #expect(client.serverBaseURL == "https://pay.bevelic.com")

        client.saveCachedEntitlement(lifetime)
        #expect(client.loadCachedEntitlement() == lifetime)
        client.clearCachedEntitlement()
        #expect(!client.loadCachedEntitlement().isCurrentlyValid)

        let r1 = AlipayNowPayClient.makeIdempotentRequestNo(prefix: "buy")
        let r2 = AlipayNowPayClient.makeIdempotentRequestNo(prefix: "buy")
        #expect(r1.hasPrefix("buy_"))
        #expect(r1 != r2)

        // Verify live Alipay purchase response decoding:
        // - `scannableURL` prefers direct `alipays://` scheme so Alipay scanner jumps straight to order checkout
        // - `webBrowserURL` prefers HTTPS `purchase_qr_code` for opening in browser
        let liveJSON = """
        {
          "out_request_no": "buy_live_001",
          "out_product_id": "DIRECT_0daad976734d3920845577adfcbf7276",
          "purchase_url": "alipays://platformapi/startapp?appId=2021006180624128",
          "raw": {
            "purchase_qr_code": "https://mobilecodec.alipay.com/show.htm?code=test123",
            "expire_time": "2026-12-23 21:27:51"
          },
          "mode": "live"
        }
        """
        let decodedOrder = try! JSONDecoder().decode(NowPayPurchaseOrder.self, from: Data(liveJSON.utf8))
        #expect(decodedOrder.purchaseQrCode == "https://mobilecodec.alipay.com/show.htm?code=test123")
        #expect(decodedOrder.expireTime == "2026-12-23 21:27:51")
        #expect(decodedOrder.scannableURL == "alipays://platformapi/startapp?appId=2021006180624128")
        #expect(decodedOrder.webBrowserURL?.absoluteString == "https://mobilecodec.alipay.com/show.htm?code=test123")

        // Verify 7-day background refresh interval & 14-day offline grace period
        let baseNow = Date()
        client.saveCachedEntitlement(lifetime, verifiedAt: baseNow)
        #expect(!client.needsBackgroundRefresh(now: baseNow.addingTimeInterval(3 * 86_400)))
        #expect(!client.isOfflineGraceExpired(now: baseNow.addingTimeInterval(3 * 86_400)))

        #expect(client.needsBackgroundRefresh(now: baseNow.addingTimeInterval(8 * 86_400)))
        #expect(!client.isOfflineGraceExpired(now: baseNow.addingTimeInterval(8 * 86_400)))

        #expect(client.needsBackgroundRefresh(now: baseNow.addingTimeInterval(15 * 86_400)))
        #expect(client.isOfflineGraceExpired(now: baseNow.addingTimeInterval(15 * 86_400)))
        #expect(client.daysSinceLastVerification(now: baseNow.addingTimeInterval(15 * 86_400)) == 15)
    }
}
