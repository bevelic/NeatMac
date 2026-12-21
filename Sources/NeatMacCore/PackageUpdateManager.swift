import Foundation

public enum PackageEcosystem: String, CaseIterable, Identifiable, Codable, Sendable {
    case homebrew
    case npm
    case pnpm
    case yarn
    case bun
    case pip
    case uv
    case poetry
    case conda
    case cargo
    case rubygems

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .homebrew: return "Homebrew"
        case .npm: return "npm"
        case .pnpm: return "pnpm"
        case .yarn: return "Yarn"
        case .bun: return "Bun"
        case .pip: return "pip"
        case .uv: return "uv"
        case .poetry: return "Poetry"
        case .conda: return "Conda"
        case .cargo: return "Cargo"
        case .rubygems: return "RubyGems"
        }
    }

    public var categoryLabel: String {
        switch self {
        case .homebrew: return "macOS 应用 / CLI"
        case .npm, .pnpm, .yarn, .bun: return "JavaScript / Node.js"
        case .pip, .uv, .poetry, .conda: return "Python"
        case .cargo: return "Rust"
        case .rubygems: return "Ruby"
        }
    }

    public var binaryNames: [String] {
        switch self {
        case .homebrew: return ["brew"]
        case .npm: return ["npm"]
        case .pnpm: return ["pnpm"]
        case .yarn: return ["yarn"]
        case .bun: return ["bun"]
        case .pip: return ["pip3", "pip"]
        case .uv: return ["uv"]
        case .poetry: return ["poetry"]
        case .conda: return ["conda"]
        case .cargo: return ["cargo"]
        case .rubygems: return ["gem"]
        }
    }

    public var systemImage: String {
        switch self {
        case .homebrew: return "mug.fill"
        case .npm, .pnpm, .yarn, .bun: return "shippingbox.fill"
        case .pip, .uv, .poetry, .conda: return "terminal.fill"
        case .cargo: return "gearshape.2.fill"
        case .rubygems: return "diamond.fill"
        }
    }
}

public struct PackageUpdateItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let ecosystem: PackageEcosystem
    public let name: String
    public let kindLabel: String
    public let currentVersion: String
    public let latestVersion: String
    public let isCask: Bool

    public init(
        ecosystem: PackageEcosystem,
        name: String,
        kindLabel: String,
        currentVersion: String,
        latestVersion: String,
        isCask: Bool = false
    ) {
        self.id = "\(ecosystem.rawValue):\(isCask ? "cask:" : "")\(name)"
        self.ecosystem = ecosystem
        self.name = name
        self.kindLabel = kindLabel
        self.currentVersion = currentVersion
        self.latestVersion = latestVersion
        self.isCask = isCask
    }
}

public struct IgnoredPackageUpdate: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let ecosystem: PackageEcosystem
    public let name: String
    public let ignoredVersion: String
    public let createdAt: Date

    public init(ecosystem: PackageEcosystem, name: String, ignoredVersion: String, createdAt: Date = Date()) {
        self.id = "\(ecosystem.rawValue):\(name)"
        self.ecosystem = ecosystem
        self.name = name
        self.ignoredVersion = ignoredVersion
        self.createdAt = createdAt
    }
}

public struct EcosystemScanResult: Identifiable, Sendable {
    public let ecosystem: PackageEcosystem
    public let isInstalled: Bool
    public let binaryPath: String?
    public let items: [PackageUpdateItem]
    public let errorMessage: String?

    public var id: PackageEcosystem { ecosystem }

    public init(
        ecosystem: PackageEcosystem,
        isInstalled: Bool,
        binaryPath: String?,
        items: [PackageUpdateItem],
        errorMessage: String? = nil
    ) {
        self.ecosystem = ecosystem
        self.isInstalled = isInstalled
        self.binaryPath = binaryPath
        self.items = items
        self.errorMessage = errorMessage
    }
}

public struct PackageUpgradeResult: Sendable {
    public let item: PackageUpdateItem
    public let succeeded: Bool
    public let message: String

    public init(item: PackageUpdateItem, succeeded: Bool, message: String) {
        self.item = item
        self.succeeded = succeeded
        self.message = message
    }
}

/// Persists ignored package updates so users can permanently skip unwanted upgrades and restore them anytime.
public final class IgnoredPackageUpdateStore: @unchecked Sendable {
    private let fileURL: URL
    private let lock = NSLock()
    private var entries: [IgnoredPackageUpdate] = []

    public static var defaultStorageURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/NeatMac/ignored_package_updates.json")
    }

    public init(fileURL: URL = IgnoredPackageUpdateStore.defaultStorageURL) {
        self.fileURL = fileURL
        self.entries = Self.load(from: fileURL)
    }

    public func allEntries() -> [IgnoredPackageUpdate] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }

    public func ignore(_ item: PackageUpdateItem) {
        let entry = IgnoredPackageUpdate(
            ecosystem: item.ecosystem,
            name: item.name,
            ignoredVersion: item.latestVersion
        )
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll { $0.id == entry.id }
        entries.insert(entry, at: 0)
        saveLocked()
    }

    public func remove(id: String) {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll { $0.id == id }
        saveLocked()
    }

    public func isIgnored(_ item: PackageUpdateItem) -> Bool {
        let key = "\(item.ecosystem.rawValue):\(item.name)"
        lock.lock()
        defer { lock.unlock() }
        return entries.contains { $0.id == key }
    }

    private func saveLocked() {
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(entries) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }

    private static func load(from url: URL) -> [IgnoredPackageUpdate] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([IgnoredPackageUpdate].self, from: data)) ?? []
    }
}

/// Detects outdated apps/packages across 11 macOS & developer ecosystems and executes single or batch upgrades.
public struct PackageUpdateManager: Sendable {
    public let homeDirectory: URL

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.homeDirectory = homeDirectory.standardizedFileURL
    }

    public func detectInstalledEcosystems() -> [PackageEcosystem: String] {
        var found: [PackageEcosystem: String] = [:]
        for eco in PackageEcosystem.allCases {
            if let path = resolveBinary(for: eco) {
                found[eco] = path
            }
        }
        return found
    }

    public func resolveBinary(for ecosystem: PackageEcosystem) -> String? {
        let searchDirs = enrichedSearchPaths()
        let fm = FileManager.default
        for name in ecosystem.binaryNames {
            for dir in searchDirs {
                let candidate = (dir as NSString).appendingPathComponent(name)
                if fm.isExecutableFile(atPath: candidate) {
                    return candidate
                }
            }
        }
        return nil
    }

    public func scan(ecosystem: PackageEcosystem) async -> EcosystemScanResult {
        guard let bin = resolveBinary(for: ecosystem) else {
            return EcosystemScanResult(ecosystem: ecosystem, isInstalled: false, binaryPath: nil, items: [])
        }

        switch ecosystem {
        case .homebrew:
            return scanHomebrew(bin: bin)
        case .npm:
            return scanNpm(bin: bin)
        case .pnpm:
            return scanPnpm(bin: bin)
        case .yarn:
            return await scanYarn(bin: bin)
        case .bun:
            return scanBun(bin: bin)
        case .pip:
            return scanPip(bin: bin)
        case .uv:
            return await scanUv(bin: bin)
        case .poetry:
            return scanPoetry(bin: bin)
        case .conda:
            return scanConda(bin: bin)
        case .cargo:
            return await scanCargo(bin: bin)
        case .rubygems:
            return scanRubyGems(bin: bin)
        }
    }

    public func upgrade(item: PackageUpdateItem) -> PackageUpgradeResult {
        guard let bin = resolveBinary(for: item.ecosystem) else {
            return PackageUpgradeResult(item: item, succeeded: false, message: "未找到 \(item.ecosystem.title) 可执行文件")
        }

        let args: [String]
        switch item.ecosystem {
        case .homebrew:
            args = item.isCask ? ["upgrade", "--cask", item.name] : ["upgrade", item.name]
        case .npm:
            args = ["install", "-g", "\(item.name)@latest"]
        case .pnpm:
            args = ["update", "-g", "--latest", item.name]
        case .yarn:
            args = ["global", "upgrade", item.name, "--latest"]
        case .bun:
            args = ["update", "-g", item.name]
        case .pip:
            args = ["install", "--upgrade", item.name]
        case .uv:
            args = ["tool", "upgrade", item.name]
        case .poetry:
            args = item.name == "poetry" ? ["self", "update"] : ["self", "add", "\(item.name)@latest"]
        case .conda:
            args = ["update", "-y", item.name]
        case .cargo:
            args = ["install", item.name]
        case .rubygems:
            if bin == "/usr/bin/gem" {
                args = ["update", "--user-install", "--no-document", item.name]
            } else {
                args = ["update", "--no-document", item.name]
            }
        }

        let useSudoAskpass = (item.ecosystem == .homebrew && item.isCask)
        var run = runCommand(executable: bin, arguments: args, timeout: 300, enableSudoAskpass: useSudoAskpass)
        var usedUserInstallFallback = (item.ecosystem == .rubygems && bin == "/usr/bin/gem")

        // PEP 668 fallback: if user explicitly upgrades a pip package on Homebrew Python, retry with --break-system-packages
        if run.exitCode != 0,
           item.ecosystem == .pip,
           (run.stderr + run.stdout).localizedCaseInsensitiveContains("externally-managed-environment") {
            run = runCommand(executable: bin, arguments: ["install", "--upgrade", "--break-system-packages", item.name], timeout: 300)
        }

        // RubyGems permission fallback: retry with --user-install when system gem dir is read-only
        if run.exitCode != 0,
           item.ecosystem == .rubygems,
           !usedUserInstallFallback {
            let combined = run.stderr + "\n" + run.stdout
            if combined.localizedCaseInsensitiveContains("FilePermissionError")
                || combined.localizedCaseInsensitiveContains("write permissions") {
                usedUserInstallFallback = true
                run = runCommand(executable: bin, arguments: ["update", "--user-install", "--no-document", item.name], timeout: 300)
            }
        }

        if run.exitCode == 0 {
            let suffix = usedUserInstallFallback ? "（已安装到用户目录）" : ""
            return PackageUpgradeResult(item: item, succeeded: true, message: "已更新至 \(item.latestVersion)\(suffix)")
        } else {
            let combined = run.stderr + "\n" + run.stdout
            if item.ecosystem == .rubygems,
               combined.localizedCaseInsensitiveContains("FilePermissionError")
                || combined.localizedCaseInsensitiveContains("write permissions") {
                return PackageUpgradeResult(
                    item: item,
                    succeeded: false,
                    message: "系统自带 Ruby 目录受权限保护，建议通过 Homebrew 安装 Ruby 或忽略此系统默认 Gem"
                )
            }
            if item.ecosystem == .rubygems,
               bin == "/usr/bin/gem",
               combined.localizedCaseInsensitiveContains("requires Ruby version") {
                return PackageUpgradeResult(
                    item: item,
                    succeeded: false,
                    message: "macOS 系统自带 Ruby 版本过旧，不支持该 Gem 新版本（可安装 Homebrew Ruby 或忽略）"
                )
            }
            let conciseError = Self.extractMeaningfulError(stderr: run.stderr, stdout: run.stdout, exitCode: run.exitCode)
            return PackageUpgradeResult(item: item, succeeded: false, message: conciseError)
        }
    }

    /// Force-removes an orphaned Homebrew Cask record whose `.app` was already deleted outside Homebrew.
    public func forceUninstallOrphanCask(name: String) -> (succeeded: Bool, message: String) {
        guard let bin = resolveBinary(for: .homebrew) else {
            return (false, "未找到 Homebrew")
        }
        let run = runCommand(executable: bin, arguments: ["uninstall", "--cask", "--force", name], timeout: 60)
        if run.exitCode == 0 {
            return (true, "已清理残留的 Homebrew Cask 记录：\(name)")
        }
        return (false, Self.extractMeaningfulError(stderr: run.stderr, stdout: run.stdout, exitCode: run.exitCode))
    }

    /// Extracts the real error reason (preferring `Error:` lines or the tail of stderr)
    /// instead of leading progress lines like `==> Fetching downloads...`.
    public static func extractMeaningfulError(stderr: String, stdout: String, exitCode: Int32) -> String {
        let combined = [stderr, stdout]
            .joined(separator: "\n")
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let nonProgress = combined.filter {
            !$0.hasPrefix("==>") && !$0.hasPrefix("✔") && !$0.hasPrefix("✓")
        }

        if let errorLine = nonProgress.last(where: {
            $0.localizedCaseInsensitiveContains("error:")
                || $0.localizedCaseInsensitiveContains("failed")
                || $0.localizedCaseInsensitiveContains("password")
                || $0.localizedCaseInsensitiveContains("permission denied")
                || $0.localizedCaseInsensitiveContains("externally-managed-environment")
        }) {
            return String(errorLine.prefix(240))
        }

        let tail = nonProgress.suffix(2).joined(separator: " ")
        if !tail.isEmpty {
            return String(tail.prefix(240))
        }
        return combined.last.map { String($0.prefix(240)) } ?? "退出码 \(exitCode)"
    }

    // MARK: - Ecosystem Scanners

    private func scanHomebrew(bin: String) -> EcosystemScanResult {
        let result = runCommand(executable: bin, arguments: ["outdated", "--json=v2"], timeout: 60)
        guard result.exitCode == 0, let data = result.stdout.data(using: .utf8) else {
            return EcosystemScanResult(
                ecosystem: .homebrew,
                isInstalled: true,
                binaryPath: bin,
                items: [],
                errorMessage: result.stderr.isEmpty ? "Homebrew 检查失败" : String(result.stderr.prefix(160))
            )
        }
        let items = Self.parseHomebrewOutdatedJSON(data)
        return EcosystemScanResult(ecosystem: .homebrew, isInstalled: true, binaryPath: bin, items: items)
    }

    public static func parseHomebrewOutdatedJSON(_ data: Data) -> [PackageUpdateItem] {
        struct Formula: Decodable {
            let name: String
            let installed_versions: [String]
            let current_version: String
        }
        struct Cask: Decodable {
            let name: String
            let installed_versions: [String]
            let current_version: String
        }
        struct Payload: Decodable {
            let formulae: [Formula]?
            let casks: [Cask]?
        }
        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data) else { return [] }
        var items: [PackageUpdateItem] = []
        for cask in decoded.casks ?? [] {
            items.append(PackageUpdateItem(
                ecosystem: .homebrew,
                name: cask.name,
                kindLabel: "macOS 应用 (Cask)",
                currentVersion: cask.installed_versions.first ?? "—",
                latestVersion: cask.current_version,
                isCask: true
            ))
        }
        for formula in decoded.formulae ?? [] {
            items.append(PackageUpdateItem(
                ecosystem: .homebrew,
                name: formula.name,
                kindLabel: "Formula",
                currentVersion: formula.installed_versions.first ?? "—",
                latestVersion: formula.current_version,
                isCask: false
            ))
        }
        return items
    }

    private func scanNpm(bin: String) -> EcosystemScanResult {
        // `npm outdated` exits with code 1 when outdated packages exist!
        let result = runCommand(executable: bin, arguments: ["outdated", "-g", "--json"], timeout: 45)
        guard let data = result.stdout.data(using: .utf8), !result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return EcosystemScanResult(ecosystem: .npm, isInstalled: true, binaryPath: bin, items: [])
        }
        let items = Self.parseNpmOutdatedJSON(data, ecosystem: .npm, kindLabel: "npm 全局包")
        return EcosystemScanResult(ecosystem: .npm, isInstalled: true, binaryPath: bin, items: items)
    }

    private func scanPnpm(bin: String) -> EcosystemScanResult {
        let result = runCommand(executable: bin, arguments: ["outdated", "-g", "--format", "json"], timeout: 45)
        guard let data = result.stdout.data(using: .utf8), !result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return EcosystemScanResult(ecosystem: .pnpm, isInstalled: true, binaryPath: bin, items: [])
        }
        let items = Self.parseNpmOutdatedJSON(data, ecosystem: .pnpm, kindLabel: "pnpm 全局包")
        return EcosystemScanResult(ecosystem: .pnpm, isInstalled: true, binaryPath: bin, items: items)
    }

    public static func parseNpmOutdatedJSON(_ data: Data, ecosystem: PackageEcosystem, kindLabel: String) -> [PackageUpdateItem] {
        struct Entry: Decodable {
            let current: String?
            let latest: String?
        }
        guard let map = try? JSONDecoder().decode([String: Entry].self, from: data) else { return [] }
        return map.compactMap { name, entry in
            guard let latest = entry.latest, !latest.isEmpty else { return nil }
            let current = entry.current ?? "—"
            guard current != latest else { return nil }
            return PackageUpdateItem(
                ecosystem: ecosystem,
                name: name,
                kindLabel: kindLabel,
                currentVersion: current,
                latestVersion: latest
            )
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func scanYarn(bin: String) async -> EcosystemScanResult {
        let result = runCommand(executable: bin, arguments: ["global", "list", "--depth=0"], timeout: 30)
        guard result.exitCode == 0 else {
            return EcosystemScanResult(ecosystem: .yarn, isInstalled: true, binaryPath: bin, items: [])
        }
        // Parse lines like: info "typescript@5.4.5" has binaries:
        var installed: [(String, String)] = []
        for line in result.stdout.split(separator: "\n") {
            let s = String(line)
            if let range = s.range(of: #""([^"]+)@([^"@]+)""#, options: .regularExpression) {
                let token = String(s[range]).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                if let atIdx = token.lastIndex(of: "@") {
                    let pkg = String(token[..<atIdx])
                    let ver = String(token[token.index(after: atIdx)...])
                    if !pkg.isEmpty && !ver.isEmpty {
                        installed.append((pkg, ver))
                    }
                }
            }
        }

        var items: [PackageUpdateItem] = []
        for (pkg, ver) in installed {
            if let latest = await fetchNpmRegistryLatest(packageName: pkg),
               UpdateChecker.isNewer(remoteVersion: latest, than: ver) {
                items.append(PackageUpdateItem(
                    ecosystem: .yarn,
                    name: pkg,
                    kindLabel: "Yarn 全局包",
                    currentVersion: ver,
                    latestVersion: latest
                ))
            }
        }
        return EcosystemScanResult(ecosystem: .yarn, isInstalled: true, binaryPath: bin, items: items)
    }

    private func scanBun(bin: String) -> EcosystemScanResult {
        let result = runCommand(executable: bin, arguments: ["outdated", "-g"], timeout: 30)
        var items: [PackageUpdateItem] = []
        for line in result.stdout.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("|") else { continue }
            let cols = trimmed.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            guard cols.count >= 4 else { continue }
            let name = cols[0]
            let current = cols[1]
            let latest = cols[3]
            if name.lowercased() == "package" || name.hasPrefix("-") || name.isEmpty || current == latest {
                continue
            }
            items.append(PackageUpdateItem(
                ecosystem: .bun,
                name: name,
                kindLabel: "Bun 全局包",
                currentVersion: current,
                latestVersion: latest
            ))
        }
        return EcosystemScanResult(ecosystem: .bun, isInstalled: true, binaryPath: bin, items: items)
    }

    private func scanPip(bin: String) -> EcosystemScanResult {
        let result = runCommand(executable: bin, arguments: ["list", "--outdated", "--format=json"], timeout: 60)
        guard result.exitCode == 0, let data = result.stdout.data(using: .utf8) else {
            return EcosystemScanResult(ecosystem: .pip, isInstalled: true, binaryPath: bin, items: [])
        }
        let items = Self.parsePipOutdatedJSON(data)
        return EcosystemScanResult(ecosystem: .pip, isInstalled: true, binaryPath: bin, items: items)
    }

    public static func parsePipOutdatedJSON(_ data: Data) -> [PackageUpdateItem] {
        struct PipPkg: Decodable {
            let name: String
            let version: String
            let latest_version: String
        }
        guard let list = try? JSONDecoder().decode([PipPkg].self, from: data) else { return [] }
        return list.map {
            PackageUpdateItem(
                ecosystem: .pip,
                name: $0.name,
                kindLabel: "Python 包",
                currentVersion: $0.version,
                latestVersion: $0.latest_version
            )
        }
    }

    private func scanUv(bin: String) async -> EcosystemScanResult {
        let result = runCommand(executable: bin, arguments: ["tool", "list"], timeout: 30)
        guard result.exitCode == 0 else {
            return EcosystemScanResult(ecosystem: .uv, isInstalled: true, binaryPath: bin, items: [])
        }
        // Lines look like: `ruff v0.8.2`
        var tools: [(String, String)] = []
        for line in result.stdout.split(separator: "\n") {
            let s = String(line)
            guard !s.hasPrefix("-"), !s.hasPrefix(" ") else { continue }
            let parts = s.split(separator: " ")
            if parts.count >= 2 {
                let name = String(parts[0])
                let ver = String(parts[1]).trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                tools.append((name, ver))
            }
        }
        var items: [PackageUpdateItem] = []
        for (name, ver) in tools {
            if let latest = await fetchPyPILatest(packageName: name),
               UpdateChecker.isNewer(remoteVersion: latest, than: ver) {
                items.append(PackageUpdateItem(
                    ecosystem: .uv,
                    name: name,
                    kindLabel: "uv Tool",
                    currentVersion: ver,
                    latestVersion: latest
                ))
            }
        }
        return EcosystemScanResult(ecosystem: .uv, isInstalled: true, binaryPath: bin, items: items)
    }

    private func scanPoetry(bin: String) -> EcosystemScanResult {
        let result = runCommand(executable: bin, arguments: ["self", "show", "--outdated"], timeout: 45)
        guard result.exitCode == 0 else {
            return EcosystemScanResult(ecosystem: .poetry, isInstalled: true, binaryPath: bin, items: [])
        }
        var items: [PackageUpdateItem] = []
        for line in result.stdout.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            if parts.count >= 3, parts[1] != parts[2], parts[1].first?.isNumber == true, parts[2].first?.isNumber == true {
                items.append(PackageUpdateItem(
                    ecosystem: .poetry,
                    name: parts[0],
                    kindLabel: "Poetry 组件",
                    currentVersion: parts[1],
                    latestVersion: parts[2]
                ))
            }
        }
        return EcosystemScanResult(ecosystem: .poetry, isInstalled: true, binaryPath: bin, items: items)
    }

    private func scanConda(bin: String) -> EcosystemScanResult {
        let result = runCommand(executable: bin, arguments: ["update", "--dry-run", "--json", "--all"], timeout: 60)
        guard result.exitCode == 0, let data = result.stdout.data(using: .utf8) else {
            return EcosystemScanResult(ecosystem: .conda, isInstalled: true, binaryPath: bin, items: [])
        }
        struct CondaPkg: Decodable {
            let name: String
            let version: String
        }
        struct Actions: Decodable {
            let LINK: [CondaPkg]?
            let UNLINK: [CondaPkg]?
        }
        struct Payload: Decodable {
            let actions: Actions?
        }
        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data),
              let actions = decoded.actions else {
            return EcosystemScanResult(ecosystem: .conda, isInstalled: true, binaryPath: bin, items: [])
        }
        let oldByName = Dictionary(uniqueKeysWithValues: (actions.UNLINK ?? []).map { ($0.name, $0.version) })
        let items: [PackageUpdateItem] = (actions.LINK ?? []).compactMap { pkg in
            guard let oldVer = oldByName[pkg.name], oldVer != pkg.version else { return nil }
            return PackageUpdateItem(
                ecosystem: .conda,
                name: pkg.name,
                kindLabel: "Conda 包",
                currentVersion: oldVer,
                latestVersion: pkg.version
            )
        }
        return EcosystemScanResult(ecosystem: .conda, isInstalled: true, binaryPath: bin, items: items)
    }

    private func scanCargo(bin: String) async -> EcosystemScanResult {
        let result = runCommand(executable: bin, arguments: ["install", "--list"], timeout: 30)
        guard result.exitCode == 0 else {
            return EcosystemScanResult(ecosystem: .cargo, isInstalled: true, binaryPath: bin, items: [])
        }
        // Lines like: `ripgrep v14.1.0:`
        var crates: [(String, String)] = []
        for line in result.stdout.split(separator: "\n") {
            let s = String(line)
            guard !s.hasPrefix(" ") else { continue }
            let parts = s.split(separator: " ")
            if parts.count >= 2 {
                let name = String(parts[0])
                let ver = String(parts[1]).trimmingCharacters(in: CharacterSet(charactersIn: "vV:"))
                if !name.isEmpty && !ver.isEmpty && ver.first?.isNumber == true {
                    crates.append((name, ver))
                }
            }
        }
        var items: [PackageUpdateItem] = []
        for (name, ver) in crates {
            if let latest = await fetchCratesIOLatest(crateName: name),
               UpdateChecker.isNewer(remoteVersion: latest, than: ver) {
                items.append(PackageUpdateItem(
                    ecosystem: .cargo,
                    name: name,
                    kindLabel: "Cargo 二进制",
                    currentVersion: ver,
                    latestVersion: latest
                ))
            }
        }
        return EcosystemScanResult(ecosystem: .cargo, isInstalled: true, binaryPath: bin, items: items)
    }

    private func scanRubyGems(bin: String) -> EcosystemScanResult {
        let result = runCommand(executable: bin, arguments: ["outdated"], timeout: 45)
        guard result.exitCode == 0 else {
            return EcosystemScanResult(ecosystem: .rubygems, isInstalled: true, binaryPath: bin, items: [])
        }
        let items = Self.parseGemOutdatedOutput(result.stdout)
        return EcosystemScanResult(ecosystem: .rubygems, isInstalled: true, binaryPath: bin, items: items)
    }

    public static func parseGemOutdatedOutput(_ output: String) -> [PackageUpdateItem] {
        // Lines look like: `bundler (2.5.10 < 2.6.2)`
        var items: [PackageUpdateItem] = []
        for line in output.split(separator: "\n") {
            let s = line.trimmingCharacters(in: .whitespaces)
            guard let openParen = s.firstIndex(of: "("),
                  let closeParen = s.lastIndex(of: ")"),
                  openParen < closeParen else { continue }
            let name = s[..<openParen].trimmingCharacters(in: .whitespaces)
            let inside = s[s.index(after: openParen)..<closeParen]
            let comps = inside.split(separator: "<").map { $0.trimmingCharacters(in: .whitespaces) }
            if comps.count == 2 && !name.isEmpty {
                items.append(PackageUpdateItem(
                    ecosystem: .rubygems,
                    name: name,
                    kindLabel: "Ruby Gem",
                    currentVersion: comps[0],
                    latestVersion: comps[1]
                ))
            }
        }
        return items
    }

    // MARK: - Registry Lookups & Process Runner

    private func fetchNpmRegistryLatest(packageName: String) async -> String? {
        guard let encoded = packageName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://registry.npmjs.org/\(encoded)/latest") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj["version"] as? String
    }

    private func fetchPyPILatest(packageName: String) async -> String? {
        guard let url = URL(string: "https://pypi.org/pypi/\(packageName)/json") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let info = obj["info"] as? [String: Any] else { return nil }
        return info["version"] as? String
    }

    private func fetchCratesIOLatest(crateName: String) async -> String? {
        guard let url = URL(string: "https://crates.io/api/v1/crates/\(crateName)") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("NeatMac/1.4 (https://github.com/bevelic/NeatMac)", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let crate = obj["crate"] as? [String: Any] else { return nil }
        return (crate["max_stable_version"] as? String) ?? (crate["max_version"] as? String)
    }

    private func enrichedSearchPaths() -> [String] {
        let home = homeDirectory.path
        var dirs: [String] = [
            "/opt/homebrew/opt/ruby/bin",
            "/usr/local/opt/ruby/bin",
            "/opt/homebrew/bin",
            "/opt/homebrew/sbin",
            "/usr/local/bin",
            "/usr/local/sbin",
            "\(home)/.cargo/bin",
            "\(home)/.bun/bin",
            "\(home)/.local/bin",
            "\(home)/.poetry/bin",
            "\(home)/Library/pnpm",
            "\(home)/.pyenv/shims",
            "\(home)/.rbenv/shims",
            "\(home)/.asdf/shims",
            "\(home)/.mise/shims",
            "\(home)/.rvm/bin",
            "\(home)/miniconda3/bin",
            "\(home)/anaconda3/bin",
            "/opt/miniconda3/bin",
            "/opt/homebrew/Caskroom/miniconda/base/bin",
            "/opt/homebrew/Caskroom/miniforge/base/bin"
        ]

        // Include newest nvm node bin if present
        let nvmDir = homeDirectory.appendingPathComponent(".nvm/versions/node", isDirectory: true)
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: nvmDir.path) {
            for ver in versions.sorted().reversed() {
                dirs.append(nvmDir.appendingPathComponent(ver).appendingPathComponent("bin").path)
            }
        }

        if let envPath = ProcessInfo.processInfo.environment["PATH"] {
            dirs.append(contentsOf: envPath.split(separator: ":").map(String.init))
        }
        dirs.append(contentsOf: ["/usr/bin", "/bin"])
        return dirs
    }

    private func runCommand(
        executable: String,
        arguments: [String],
        timeout: TimeInterval,
        enableSudoAskpass: Bool = false
    ) -> (exitCode: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        var env = ProcessInfo.processInfo.environment
        env["PATH"] = enrichedSearchPaths().joined(separator: ":")
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        env["NO_COLOR"] = "1"

        var tempAskpassURL: URL?
        if enableSudoAskpass {
            if let askpass = createSudoAskpassScript() {
                tempAskpassURL = askpass
                env["SUDO_ASKPASS"] = askpass.path
            }
        }
        defer {
            if let tempAskpassURL {
                try? FileManager.default.removeItem(at: tempAskpassURL)
            }
        }

        process.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        // Drain stdout & stderr concurrently to prevent 64KB pipe buffer deadlock on verbose upgrades
        final class DataBox: @unchecked Sendable {
            var data = Data()
        }
        let outBox = DataBox()
        let errBox = DataBox()
        let readGroup = DispatchGroup()

        do {
            try process.run()
        } catch {
            return (-1, "", error.localizedDescription)
        }

        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }
        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            return (-2, "", "命令执行超时")
        }

        readGroup.wait()
        let stdout = String(data: outBox.data, encoding: .utf8) ?? ""
        let stderr = String(data: errBox.data, encoding: .utf8) ?? ""
        return (process.terminationStatus, stdout, stderr)
    }

    /// Creates a temporary `SUDO_ASKPASS` script that prompts for the user's macOS password
    /// via a native hidden-answer dialog targeted at System Events (so non-TTY `sudo -A` allows UI).
    private func createSudoAskpassScript() -> URL? {
        let scriptURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("neatmac-askpass-\(UUID().uuidString.prefix(8)).sh")
        let script = """
        #!/bin/bash
        /usr/bin/osascript <<'EOF' 2>/dev/null
        tell application "System Events"
            activate
            text returned of (display dialog "Homebrew 正在更新需要管理员权限的应用，请输入您的 macOS 登录密码：" default answer "" with hidden answer with title "NeatMac 管理员授权" buttons {"取消", "确定"} default button "确定")
        end tell
        EOF
        """
        do {
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)
            return scriptURL
        } catch {
            return nil
        }
    }
}
