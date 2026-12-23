import Foundation

public enum DevJunkCategory: String, CaseIterable, Identifiable, Sendable {
    case xcode = "Xcode 垃圾"
    case homebrew = "Homebrew 缓存"
    case nodeCaches = "Node / JS 缓存"
    case devToolCaches = "开发工具与包缓存"
    case aiAndDocker = "AI 与 Docker 缓存"
    case rustTargets = "Rust 构建目录"
    case nodeModules = "Node 模块"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .xcode: return "DerivedData、模拟器缓存、Archives 与 iOS DeviceSupport"
        case .homebrew: return "Homebrew 下载安装包缓存"
        case .nodeCaches: return "npm、pnpm、Yarn、Bun 本地包缓存"
        case .devToolCaches: return "SwiftPM、CocoaPods、Gradle、Maven、Cargo、Go、pip / uv 缓存"
        case .aiAndDocker: return "HuggingFace、Ollama 日志、Docker Buildx 等缓存"
        case .rustTargets: return "各 Rust 项目中的 target 编译产物目录（可随时 cargo build 重建）"
        case .nodeModules: return "各前端项目中的 node_modules 依赖目录（可随时 npm/pnpm install 恢复）"
        }
    }

    public var systemImage: String {
        switch self {
        case .xcode: return "hammer.fill"
        case .homebrew: return "mug.fill"
        case .nodeCaches: return "leaf.fill"
        case .devToolCaches: return "wrench.and.screwdriver.fill"
        case .aiAndDocker: return "cpu.fill"
        case .rustTargets: return "gearshape.2.fill"
        case .nodeModules: return "shippingbox.fill"
        }
    }
}

public struct DevJunkItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let detail: String
    public let size: Int64
    public let modifiedDate: Date
    public let category: DevJunkCategory

    public init(
        url: URL,
        name: String? = nil,
        detail: String,
        size: Int64,
        modifiedDate: Date = .distantPast,
        category: DevJunkCategory
    ) {
        let standardized = url.standardizedFileURL
        self.id = standardized.path
        self.url = standardized
        self.name = name ?? standardized.lastPathComponent
        self.detail = detail
        self.size = size
        self.modifiedDate = modifiedDate
        self.category = category
    }
}

public struct DevJunkCategoryGroup: Identifiable, Hashable, Sendable {
    public let category: DevJunkCategory
    public let items: [DevJunkItem]

    public var id: DevJunkCategory { category }

    public init(category: DevJunkCategory, items: [DevJunkItem]) {
        self.category = category
        self.items = items
    }

    public var totalSize: Int64 {
        items.reduce(0) { $0 + $1.size }
    }
}

/// Comprehensive macOS developer cache & project build artifact scanner.
public struct DeveloperCleanerScanner: Sendable {
    public let homeDirectory: URL
    public let safetyPolicy: SafetyPolicy

    private static let skippedProjectSearchRoots: Set<String> = [
        "Library", "Applications", ".Trash", "Pictures", "Music", "Movies", "Public"
    ]

    private static let skippedPackageExts: Set<String> = [
        "app", "framework", "photoslibrary", "musiclibrary", "bundle", "xcodeproj", "xcworkspace"
    ]

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        safetyPolicy: SafetyPolicy? = nil
    ) {
        let normalized = homeDirectory.standardizedFileURL
        self.homeDirectory = normalized
        self.safetyPolicy = safetyPolicy ?? SafetyPolicy(homeDirectory: normalized)
    }

    public func scanAll(exclusions: ExclusionStore? = nil) -> [DevJunkCategoryGroup] {
        let xcodeItems = scanXcode(exclusions: exclusions)
        let brewItems = scanHomebrew(exclusions: exclusions)
        let nodeCacheItems = scanNodeCaches(exclusions: exclusions)
        let devToolItems = scanDevToolCaches(exclusions: exclusions)
        let aiDockerItems = scanAIAndDocker(exclusions: exclusions)
        let (rustItems, nodeModItems) = scanProjectArtifacts(exclusions: exclusions)

        return [
            DevJunkCategoryGroup(category: .xcode, items: xcodeItems),
            DevJunkCategoryGroup(category: .devToolCaches, items: devToolItems),
            DevJunkCategoryGroup(category: .rustTargets, items: rustItems),
            DevJunkCategoryGroup(category: .nodeModules, items: nodeModItems),
            DevJunkCategoryGroup(category: .nodeCaches, items: nodeCacheItems),
            DevJunkCategoryGroup(category: .homebrew, items: brewItems),
            DevJunkCategoryGroup(category: .aiAndDocker, items: aiDockerItems)
        ]
    }

    // MARK: - Individual Scanners

    private func scanXcode(exclusions: ExclusionStore?) -> [DevJunkItem] {
        let lib = homeDirectory.appendingPathComponent("Library", isDirectory: true)
        var items: [DevJunkItem] = []

        let expandableRoots: [(String, String)] = [
            ("Developer/Xcode/DerivedData", "Xcode DerivedData 构建缓存"),
            ("Developer/CoreSimulator/Caches", "Xcode 模拟器缓存"),
            ("Developer/Xcode/Archives", "Xcode 归档包 (Archives)"),
            ("Developer/Xcode/iOS DeviceSupport", "iOS 真机调试符号"),
            ("Developer/Xcode/watchOS DeviceSupport", "watchOS 调试符号"),
            ("Developer/Xcode/UserData/Previews", "Xcode SwiftUI Previews 缓存")
        ]

        for (relPath, detail) in expandableRoots {
            let root = lib.appendingPathComponent(relPath, isDirectory: true)
            items.append(contentsOf: listSubItems(in: root, detail: detail, category: .xcode, exclusions: exclusions))
        }

        return items.sorted { $0.size > $1.size }
    }

    private func scanHomebrew(exclusions: ExclusionStore?) -> [DevJunkItem] {
        let brewCache = homeDirectory.appendingPathComponent("Library/Caches/Homebrew", isDirectory: true)
        var items = listSubItems(in: brewCache, detail: "Homebrew 下载缓存", category: .homebrew, exclusions: exclusions)
        if items.isEmpty, let whole = makeStandaloneItem(at: brewCache, name: "Homebrew 缓存", detail: "Homebrew 下载缓存", category: .homebrew, exclusions: exclusions) {
            items.append(whole)
        }
        return items.sorted { $0.size > $1.size }
    }

    private func scanNodeCaches(exclusions: ExclusionStore?) -> [DevJunkItem] {
        let candidates: [(String, String, String)] = [
            (".npm/_cacache", "npm 缓存", "npm 全局包下载缓存"),
            ("Library/Caches/Yarn", "Yarn 缓存", "Yarn 本地包缓存"),
            ("Library/pnpm/store", "pnpm Store", "pnpm 内容寻址包仓库"),
            (".pnpm-store", "pnpm Store (Home)", "pnpm 本地包仓库"),
            (".bun/install/cache", "Bun 缓存", "Bun 包管理缓存"),
            ("Library/Caches/typescript", "TypeScript 缓存", "TypeScript 语言服务缓存")
        ]
        return collectStandalone(candidates, category: .nodeCaches, exclusions: exclusions)
    }

    private func scanDevToolCaches(exclusions: ExclusionStore?) -> [DevJunkItem] {
        let candidates: [(String, String, String)] = [
            ("Library/Caches/org.swift.swiftpm", "SwiftPM 缓存 (Caches)", "Swift Package Manager 依赖缓存"),
            ("Library/org.swift.swiftpm", "SwiftPM 本地仓库", "Swift Package Manager 缓存"),
            ("Library/Caches/CocoaPods", "CocoaPods 缓存", "CocoaPods 本地包缓存"),
            ("Library/Caches/org.carthage.CarthageKit", "Carthage 缓存", "Carthage 构建缓存"),
            (".gradle/caches", "Gradle 缓存", "Gradle 依赖与构建缓存"),
            (".m2/repository", "Maven 本地仓库", "Maven 依赖缓存"),
            ("go/pkg/mod/cache", "Go Module 缓存", "Go 模块下载缓存"),
            (".cargo/registry/cache", "Cargo Registry 缓存", "Rust crate 下载缓存"),
            ("Library/Caches/pip", "pip 缓存", "Python pip 包下载缓存"),
            ("Library/Caches/uv", "uv 缓存", "Python uv 包缓存"),
            (".pub-cache", "Dart / Flutter Pub 缓存", "Flutter 依赖缓存")
        ]
        return collectStandalone(candidates, category: .devToolCaches, exclusions: exclusions)
    }

    private func scanAIAndDocker(exclusions: ExclusionStore?) -> [DevJunkItem] {
        let candidates: [(String, String, String)] = [
            (".cache/huggingface", "HuggingFace 缓存", "HuggingFace 模型与数据集缓存"),
            (".ollama/logs", "Ollama 日志", "Ollama 运行日志"),
            (".cache/lm-studio", "LM Studio 缓存", "LM Studio 本地缓存"),
            (".docker/buildx", "Docker Buildx 缓存", "Docker 构建缓存"),
            ("Library/Containers/com.docker.docker/Data/log", "Docker Desktop 日志", "Docker 运行日志")
        ]
        return collectStandalone(candidates, category: .aiAndDocker, exclusions: exclusions)
    }

    /// Scans user's workspace directories (up to depth 5) for Rust `target` (with sibling `Cargo.toml`)
    /// and Node `node_modules` (with sibling `package.json`).
    private func scanProjectArtifacts(exclusions: ExclusionStore?) -> ([DevJunkItem], [DevJunkItem]) {
        let fm = FileManager.default
        guard let topDirs = try? fm.contentsOfDirectory(
            at: homeDirectory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return ([], [])
        }

        let searchRoots = topDirs.filter { url in
            let name = url.lastPathComponent
            if Self.skippedProjectSearchRoots.contains(name) { return false }
            let vals = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            return vals?.isDirectory == true && vals?.isSymbolicLink != true
        }

        final class LockedPair: @unchecked Sendable {
            private let lock = NSLock()
            private var rust: [DevJunkItem] = []
            private var node: [DevJunkItem] = []

            func append(rust localRust: [DevJunkItem], node localNode: [DevJunkItem]) {
                lock.lock()
                rust.append(contentsOf: localRust)
                node.append(contentsOf: localNode)
                lock.unlock()
            }

            func snapshot() -> ([DevJunkItem], [DevJunkItem]) {
                lock.lock()
                defer { lock.unlock() }
                return (rust, node)
            }
        }

        let collector = LockedPair()

        DispatchQueue.concurrentPerform(iterations: searchRoots.count) { index in
            let root = searchRoots[index]
            var localRust: [DevJunkItem] = []
            var localNode: [DevJunkItem] = []
            walkProjectTree(
                directory: root,
                depth: 0,
                maxDepth: 5,
                exclusions: exclusions,
                rustOut: &localRust,
                nodeOut: &localNode
            )
            if !localRust.isEmpty || !localNode.isEmpty {
                collector.append(rust: localRust, node: localNode)
            }
        }

        let (rustTargets, nodeModules) = collector.snapshot()
        return (
            rustTargets.sorted { $0.size > $1.size },
            nodeModules.sorted { $0.size > $1.size }
        )
    }

    private func walkProjectTree(
        directory: URL,
        depth: Int,
        maxDepth: Int,
        exclusions: ExclusionStore?,
        rustOut: inout [DevJunkItem],
        nodeOut: inout [DevJunkItem]
    ) {
        guard depth <= maxDepth else { return }
        if let exclusions, exclusions.isPathExcluded(directory) { return }

        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        let childNames = Set(children.map(\.lastPathComponent))
        let hasCargoToml = childNames.contains("Cargo.toml")
        let hasPackageJSON = childNames.contains("package.json")

        for child in children {
            let name = child.lastPathComponent
            let ext = child.pathExtension.lowercased()
            if Self.skippedPackageExts.contains(ext) { continue }
            if name == ".git" || name == ".svn" || name == "Pods" || name == ".venv" || name == "venv" { continue }

            let vals = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey])
            guard vals?.isDirectory == true, vals?.isSymbolicLink != true else { continue }
            if let exclusions, exclusions.isPathExcluded(child) { continue }

            if name == "target" && hasCargoToml {
                let size = FileSizeCalculator.size(of: child)
                if size >= 1_048_576 { // >= 1 MB
                    rustOut.append(DevJunkItem(
                        url: child,
                        name: "\(directory.lastPathComponent) / target",
                        detail: "Rust 项目构建产物",
                        size: size,
                        modifiedDate: vals?.contentModificationDate ?? .distantPast,
                        category: .rustTargets
                    ))
                }
                continue
            }

            if name == "node_modules" && hasPackageJSON {
                let size = FileSizeCalculator.size(of: child)
                if size >= 1_048_576 { // >= 1 MB
                    nodeOut.append(DevJunkItem(
                        url: child,
                        name: "\(directory.lastPathComponent) / node_modules",
                        detail: "Node.js 项目依赖目录",
                        size: size,
                        modifiedDate: vals?.contentModificationDate ?? .distantPast,
                        category: .nodeModules
                    ))
                }
                continue
            }

            if name == "node_modules" || name == "target" {
                continue
            }

            walkProjectTree(
                directory: child,
                depth: depth + 1,
                maxDepth: maxDepth,
                exclusions: exclusions,
                rustOut: &rustOut,
                nodeOut: &nodeOut
            )
        }
    }

    // MARK: - Helpers

    private func collectStandalone(
        _ specs: [(String, String, String)],
        category: DevJunkCategory,
        exclusions: ExclusionStore?
    ) -> [DevJunkItem] {
        var items: [DevJunkItem] = []
        for (relPath, title, detail) in specs {
            let url = homeDirectory.appendingPathComponent(relPath, isDirectory: true)
            if let item = makeStandaloneItem(at: url, name: title, detail: detail, category: category, exclusions: exclusions) {
                items.append(item)
            }
        }
        return items.sorted { $0.size > $1.size }
    }

    private func makeStandaloneItem(
        at url: URL,
        name: String,
        detail: String,
        category: DevJunkCategory,
        exclusions: ExclusionStore?
    ) -> DevJunkItem? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return nil }
        if let exclusions, exclusions.isPathExcluded(url) { return nil }
        guard safetyPolicy.isUserWritable(url) else { return nil }
        let size = FileSizeCalculator.size(of: url)
        guard size > 0 else { return nil }
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        return DevJunkItem(url: url, name: name, detail: detail, size: size, modifiedDate: modified, category: category)
    }

    private func listSubItems(
        in directory: URL,
        detail: String,
        category: DevJunkCategory,
        exclusions: ExclusionStore?
    ) -> [DevJunkItem] {
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var items: [DevJunkItem] = []
        for child in children {
            if let exclusions, exclusions.isPathExcluded(child) { continue }
            guard safetyPolicy.isUserWritable(child) else { continue }
            let size = FileSizeCalculator.size(of: child)
            guard size > 0 else { continue }
            let modified = (try? child.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            items.append(DevJunkItem(
                url: child,
                name: child.lastPathComponent,
                detail: detail,
                size: size,
                modifiedDate: modified,
                category: category
            ))
        }
        return items
    }
}
