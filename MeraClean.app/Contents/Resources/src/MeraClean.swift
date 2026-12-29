import SwiftUI
import AppKit

// MARK: - Models

enum CategoryKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case appCache, appData, logs, xcode, devCache, nodeModules, rebuildable, installers, largeOld, trash
    var id: String { rawValue }

    var title: String {
        switch self {
        case .appCache: return "Cache ứng dụng"
        case .appData: return "Data app (Zalo, Slack…)"
        case .logs: return "Log & báo cáo crash"
        case .xcode: return "Xcode & Simulator"
        case .devCache: return "Cache công cụ dev"
        case .nodeModules: return "node_modules cũ"
        case .rebuildable: return "Build & model AI"
        case .installers: return "File cài đặt"
        case .largeOld: return "File lớn & cũ"
        case .trash: return "Thùng rác"
        }
    }

    var icon: String {
        switch self {
        case .appCache: return "archivebox"
        case .appData: return "bubble.left.and.bubble.right"
        case .logs: return "doc.text"
        case .xcode: return "hammer"
        case .devCache: return "shippingbox"
        case .nodeModules: return "folder"
        case .rebuildable: return "hammer.circle"
        case .installers: return "externaldrive"
        case .largeOld: return "tray.full"
        case .trash: return "trash"
        }
    }

    var color: Color {
        switch self {
        case .appCache: return .blue
        case .appData: return .cyan
        case .logs: return .gray
        case .xcode: return .indigo
        case .devCache: return .orange
        case .nodeModules: return .green
        case .rebuildable: return .teal
        case .installers: return .purple
        case .largeOld: return .pink
        case .trash: return .red
        }
    }

    var info: String {
        switch self {
        case .appCache: return "Cache trong ~/Library/Caches (bỏ qua cache hệ thống com.apple.*). App sẽ tự tạo lại khi cần — nên tắt app tương ứng trước khi dọn."
        case .appData: return "Cache mà Zalo, Slack, Chrome, VS Code… để trong ~/Library/Application Support; app tự tạo lại. App đang mở thì phải thoát hẳn mới dọn được. Riêng database tin nhắn Zalo không được liệt kê, vì xoá là mất lịch sử chat trên máy này."
        case .logs: return "Log và báo cáo crash trong ~/Library/Logs."
        case .xcode: return "DerivedData, DeviceSupport, cache Simulator. Xcode tự tạo lại khi build hoặc cắm máy."
        case .devCache: return "Cache của npm, Gradle, Yarn, Bun, CocoaPods, pub, ~/.cache… Sẽ tải lại khi cần. Mục tải lại lâu được bỏ chọn sẵn."
        case .nodeModules: return "node_modules trong ~/Projects không đụng tới hơn 30 ngày. Chạy lại npm/yarn install khi cần."
        case .rebuildable: return "Pods, thư mục build, .gradle, .next… trong ~/Projects và model AI đã tải. Build hoặc tải lại là có. Chỉ chọn sẵn project không đụng tới hơn 30 ngày."
        case .installers: return "File .dmg, .pkg, .xip, .iso trong Downloads và Desktop."
        case .largeOld: return "File ≥ 500 MB, hoặc ≥ 50 MB không dùng hơn 90 ngày, trong Downloads, Desktop, Documents, Movies, Projects và máy ảo Android. Ngày dùng cuối do macOS ghi nên chỉ là ước lượng. Không chọn sẵn — hãy xem kỹ trước khi dọn."
        case .trash: return "Những gì đang nằm trong Thùng rác. Dọn sạch là xoá vĩnh viễn."
        }
    }
}

struct JunkItem: Identifiable, Sendable {
    let id = UUID()
    let url: URL
    let size: Int64
    var date: Date?
    var selected: Bool
    var label: String? = nil
    var hint: String? = nil
    var name: String { label ?? url.lastPathComponent }
}

struct ScanResult: Sendable {
    var items: [JunkItem] = []
    var note: String? = nil
}

struct JunkCategory: Identifiable {
    let kind: CategoryKind
    var items: [JunkItem] = []
    var note: String? = nil
    var scanned = false
    var id: CategoryKind { kind }
    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
    var selectedSize: Int64 { items.filter { $0.selected }.reduce(0) { $0 + $1.size } }
}

let sizeFormatter: ByteCountFormatter = {
    let f = ByteCountFormatter()
    f.countStyle = .file
    f.allowsNonnumericFormatting = false
    return f
}()

func fmtSize(_ b: Int64) -> String { b == 0 ? "0 KB" : sizeFormatter.string(fromByteCount: b) }

enum Pane: Hashable { case overview, category(CategoryKind) }

struct Banner: Equatable {
    let text: String
    var warning = false
}

struct DiskInfo {
    let name: String
    let total: Int64
    let free: Int64
    var used: Int64 { total - free }
}

func pretty(_ url: URL) -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let p = url.path
    return p.hasPrefix(home) ? "~" + String(p.dropFirst(home.count)) : p
}

// MARK: - Scanner

enum JunkScanner {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let MB: Int64 = 1_048_576
    static let sizeKeys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
    static let fullDiskHint = "Hãy cấp Full Disk Access cho MeraClean trong System Settings › Privacy & Security rồi quét lại."

    static func path(_ rel: String) -> URL { home.appendingPathComponent(rel) }

    static func disk() -> DiskInfo? {
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let total = v.volumeTotalCapacity, let free = v.volumeAvailableCapacityForImportantUsage else { return nil }
        return DiskInfo(name: v.volumeName ?? "Ổ đĩa", total: Int64(total), free: free)
    }
    static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    static func size(of url: URL) -> Int64 {
        guard let v = try? url.resourceValues(forKeys: sizeKeys) else { return 0 }
        if v.isSymbolicLink == true { return 0 }
        if v.isRegularFile == true { return Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0) }
        guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(sizeKeys),
                                                     options: [], errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        for case let f as URL in e {
            guard let fv = try? f.resourceValues(forKeys: sizeKeys), fv.isRegularFile == true else { continue }
            total += Int64(fv.totalFileAllocatedSize ?? fv.fileAllocatedSize ?? 0)
        }
        return total
    }

    static func modDate(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    static func canList(_ dir: URL) -> Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) != nil
    }

    static func item(_ url: URL, selected: Bool, minSize: Int64 = 1, label: String? = nil) -> JunkItem? {
        guard exists(url) else { return nil }
        let s = size(of: url)
        guard s >= minSize else { return nil }
        return JunkItem(url: url, size: s, date: modDate(url), selected: selected, label: label)
    }

    static func childrenScan(_ dir: URL, selected: Bool, minSize: Int64, skip: (String) -> Bool = { _ in false }) -> ScanResult {
        guard exists(dir) else { return ScanResult() }
        guard let kids = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            return ScanResult(note: "Không đọc được \(pretty(dir)). " + fullDiskHint)
        }
        return ScanResult(items: kids.filter { !skip($0.lastPathComponent) }
                                     .compactMap { item($0, selected: selected, minSize: minSize) })
    }

    static func scan(_ kind: CategoryKind) -> ScanResult {
        switch kind {
        case .appCache:
            return childrenScan(path("Library/Caches"), selected: true, minSize: MB,
                                skip: { $0.hasPrefix("com.apple.") || $0.hasPrefix("vn.mera.") })
        case .appData: return appData()
        case .logs: return childrenScan(path("Library/Logs"), selected: true, minSize: 100 * 1024)
        case .xcode: return xcode()
        case .devCache: return devCache()
        case .nodeModules: return nodeModules()
        case .rebuildable: return rebuildable()
        case .installers: return installers()
        case .largeOld: return largeOld()
        case .trash: return trash()
        }
    }

    static func xcode() -> ScanResult {
        var r = ScanResult()
        for sub in ["Library/Developer/Xcode/DerivedData",
                    "Library/Developer/Xcode/iOS DeviceSupport",
                    "Library/Developer/Xcode/watchOS DeviceSupport",
                    "Library/Developer/Xcode/tvOS DeviceSupport"] {
            let res = childrenScan(path(sub), selected: true, minSize: MB)
            r.items += res.items.map { var i = $0; i.label = "\(sub.split(separator: "/").last ?? "") › \($0.url.lastPathComponent)"; return i }
        }
        let singles: [(String, String)] = [("Library/Developer/CoreSimulator/Caches", "Simulator cache"),
                                           ("Library/Caches/com.apple.dt.Xcode", "Xcode cache")]
        for (rel, label) in singles {
            if let i = item(path(rel), selected: true, minSize: MB, label: label) { r.items.append(i) }
        }
        return r
    }

    static func devCache() -> ScanResult {
        let list: [(String, String, Bool)] = [
            (".npm/_cacache", "npm cache", true),
            (".yarn/berry/cache", "Yarn cache", true),
            (".bun/install/cache", "Bun cache", true),
            (".gradle/caches", "Gradle caches", true),
            (".gradle/wrapper/dists", "Gradle wrapper (các bản Gradle đã tải)", false),
            (".android/cache", "Android SDK cache", true),
            (".cocoapods/repos", "CocoaPods repos", false),
            (".pub-cache/hosted", "Flutter/Dart pub cache", false),
            (".expo", "Expo cache", false),
        ]
        var r = ScanResult()
        for (rel, label, sel) in list {
            if let i = item(path(rel), selected: sel, minSize: MB, label: label) { r.items.append(i) }
        }
        r.items += childrenScan(path(".cache"), selected: false, minSize: 10 * MB).items
            .map { var i = $0; i.label = "~/.cache › \($0.url.lastPathComponent)"; return i }
        return r
    }

    static func nodeModules() -> ScanResult {
        let root = path("Projects")
        guard exists(root) else { return ScanResult(note: "Không thấy thư mục ~/Projects.") }
        let cutoff = Date().addingTimeInterval(-30 * 86400)
        let skipNames: Set<String> = ["Pods", "build", "DerivedData", "vendor", "Library", "dist"]
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        var r = ScanResult()
        var stack: [(URL, Int)] = [(root, 0)]
        while let entry = stack.popLast() {
            let (dir, depth) = entry
            guard let kids = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys,
                                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for k in kids {
                guard let v = try? k.resourceValues(forKeys: Set(keys)), v.isDirectory == true, v.isSymbolicLink != true else { continue }
                let name = k.lastPathComponent
                if name == "node_modules" {
                    let last = [modDate(k), modDate(dir.appendingPathComponent("package.json")),
                                modDate(dir.appendingPathComponent("package-lock.json")),
                                modDate(dir.appendingPathComponent("yarn.lock"))].compactMap { $0 }.max() ?? Date()
                    if last < cutoff, let i = item(k, selected: true, minSize: MB,
                                                   label: "\(dir.lastPathComponent) › node_modules") {
                        r.items.append(i)
                    }
                } else if depth < 6 && !skipNames.contains(name) {
                    stack.append((k, depth + 1))
                }
            }
        }
        return r
    }

    static func walkFiles(in dirs: [String], maxDepth: Int, skip: Set<String> = [], _ body: (URL, URLResourceValues) -> Void) -> [String] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
                                         .contentAccessDateKey, .contentModificationDateKey, .addedToDirectoryDateKey]
        var blocked: [String] = []
        for d in dirs {
            let dir = path(d)
            guard exists(dir) else { continue }
            guard canList(dir), let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: Array(keys),
                                                                      options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                                                      errorHandler: { _, _ in true }) else { blocked.append(d); continue }
            for case let f as URL in e {
                if e.level >= maxDepth { e.skipDescendants() }
                let n = f.lastPathComponent
                if n == "node_modules" || n == ".git" || skip.contains(f.path) { e.skipDescendants(); continue }
                guard let v = try? f.resourceValues(forKeys: keys) else { continue }
                body(f, v)
            }
        }
        return blocked
    }

    static let installerExts: Set<String> = ["dmg", "pkg", "mpkg", "xip", "iso"]

    static func installers() -> ScanResult {
        var r = ScanResult()
        let blocked = walkFiles(in: ["Downloads", "Desktop"], maxDepth: 3) { f, _ in
            if installerExts.contains(f.pathExtension.lowercased()), let i = item(f, selected: true) { r.items.append(i) }
        }
        if !blocked.isEmpty { r.note = "Chưa được phép đọc: \(blocked.joined(separator: ", ")). " + fullDiskHint }
        return r
    }

    static let dataExts: Set<String> = ["db", "sqlite", "sqlite3", "realm", "mdb", "sql"]

    static func ageHint(_ used: Date) -> String {
        let days = Int(Date().timeIntervalSince(used) / 86400)
        return days >= 30 ? "Không dùng khoảng \(days / 30) tháng" : "Mới dùng gần đây"
    }

    static func largeOld() -> ScanResult {
        var r = ScanResult()
        let oldCutoff = Date().addingTimeInterval(-90 * 86400)
        func consider(_ f: URL, _ v: URLResourceValues) {
            let ext = f.pathExtension.lowercased()
            guard v.isRegularFile == true, !installerExts.contains(ext) else { return }
            let s = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            // Ngày tải về cũng tính là "dùng", vì file tải về thường giữ ngày sửa cũ.
            let used = [v.contentAccessDate, v.contentModificationDate, v.addedToDirectoryDate].compactMap { $0 }.max() ?? Date()
            if s >= 500 * MB || (s >= 50 * MB && used < oldCutoff) {
                var hint = ageHint(used)
                if dataExts.contains(ext) { hint += " · Có thể là dữ liệu thật, kiểm tra trước khi xoá" }
                // Cache Hugging Face lưu model dưới tên là mã băm.
                let isModel = f.path.contains("/hub/blobs/")
                if isModel { hint += " · Model AI (Hugging Face), tải lại được" }
                r.items.append(JunkItem(url: f, size: s, date: used, selected: false,
                                        label: isModel ? "Model AI › \(f.lastPathComponent.prefix(12))…" : nil, hint: hint))
            }
        }
        var blocked = walkFiles(in: ["Downloads", "Desktop", "Documents", "Movies"], maxDepth: 5, consider)
        // Thư mục đã có trong nhóm "Build & model AI" thì bỏ qua để không tính hai lần.
        blocked += walkFiles(in: ["Projects"], maxDepth: 14, skip: Set(rebuildableDirs().map { $0.url.path }), consider)

        let avds = (try? FileManager.default.contentsOfDirectory(at: path(".android/avd"), includingPropertiesForKeys: nil)) ?? []
        for avd in avds where avd.pathExtension == "avd" {
            let s = size(of: avd)
            guard s >= 500 * MB else { continue }
            let kids = (try? FileManager.default.contentsOfDirectory(at: avd, includingPropertiesForKeys: nil)) ?? []
            let used = kids.compactMap { modDate($0) }.max() ?? Date()
            r.items.append(JunkItem(url: avd, size: s, date: used, selected: false,
                                    label: "Máy ảo Android › \(avd.deletingPathExtension().lastPathComponent)",
                                    hint: ageHint(used) + " · Xoá là mất app và data trong máy ảo"))
        }
        if !blocked.isEmpty { r.note = "Chưa được phép đọc: \(blocked.joined(separator: ", ")). " + fullDiskHint }
        return r
    }

    // MARK: Data app

    static let appSupport = path("Library/Application Support")
    /// Tên thư mục cache của app Chromium/Electron -> có chọn sẵn không, ghi chú.
    static let chromiumCaches: [String: (Bool, String?)] = [
        "Cache": (true, nil), "Code Cache": (true, nil), "GPUCache": (true, nil),
        "DawnWebGPUCache": (true, nil), "DawnGraphiteCache": (true, nil), "GrShaderCache": (true, nil),
        "ShaderCache": (true, nil), "CachedData": (true, nil), "CachedExtensionVSIXs": (true, nil),
        "component_crx_cache": (true, nil), "ScriptCache": (true, nil),
        "CacheStorage": (false, "Dữ liệu web offline, mở lại trang sẽ tải lại"),
        "OptGuideOnDeviceModel": (false, "Model AI của Chrome, Chrome có thể tự tải lại"),
    ]

    static func appData() -> ScanResult {
        guard exists(appSupport) else { return ScanResult() }
        guard canList(appSupport) else {
            return ScanResult(note: "Không đọc được \(pretty(appSupport)). " + fullDiskHint)
        }
        var r = ScanResult()
        let running = runningAppNames()
        func add(_ url: URL, _ label: String, selected: Bool, hint: String?) {
            guard var i = item(url, selected: selected, minSize: 5 * MB, label: label) else { return }
            i.hint = hint
            if isOwnerRunning(url, running: running) {
                i.selected = false
                i.hint = (hint.map { $0 + " · " } ?? "") + "App đang mở, thoát app rồi mới dọn được"
            }
            r.items.append(i)
        }

        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        // Đây là dữ liệu thật của app, không tìm cache trong đó.
        let skipNames: Set<String> = ["IndexedDB", "File System", "Local Storage", "Database", "databases", "Extensions",
                                      "node_modules", "vm_bundles", "blob_storage", "media"]
        var stack: [(URL, Int)] = [(appSupport, 0)]
        while let (dir, depth) = stack.popLast() {
            guard let kids = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys),
                                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            let names = Set(kids.map { $0.lastPathComponent })
            for k in kids {
                let name = k.lastPathComponent
                if depth == 0 && name.hasPrefix("com.apple.") { continue }
                guard let v = try? k.resourceValues(forKeys: keys), v.isDirectory == true, v.isSymbolicLink != true,
                      !skipNames.contains(name) else { continue }
                if depth > 0, let (sel, hint) = chromiumCaches[name] {
                    // "Cache" là tên quá chung: chỉ nhận khi đúng cấu trúc Chromium.
                    if name == "Cache" && !names.contains("Code Cache") && !names.contains("GPUCache")
                        && !exists(k.appendingPathComponent("Cache_Data")) { continue }
                    let rel = k.pathComponents.dropFirst(appSupport.pathComponents.count).joined(separator: " › ")
                    add(k, rel.replacingOccurrences(of: "ZaloData", with: "Zalo"), selected: sel, hint: hint)
                } else if depth < 5 {
                    stack.append((k, depth + 1))
                }
            }
        }

        // Zalo: ảnh và file đã tải, tách theo loại. Database (tin nhắn) cố ý không liệt kê.
        let media = appSupport.appendingPathComponent("ZaloData/media")
        for user in (try? FileManager.default.contentsOfDirectory(at: media, includingPropertiesForKeys: nil)) ?? [] {
            for (sub, label) in [("ZaloDownloads/resource", "Zalo › Ảnh & video trong chat"),
                                 ("ZaloDownloads/file", "Zalo › File đã nhận")] {
                add(user.appendingPathComponent(sub), label, selected: false,
                    hint: "Tin nhắn vẫn còn, nhưng ảnh/file cũ có thể không tải lại được")
            }
        }
        return r
    }

    static func normalized(_ s: String) -> String { String(s.lowercased().filter { $0.isLetter || $0.isNumber }) }

    static func runningAppNames() -> Set<String> {
        var names: Set<String> = []
        for a in NSWorkspace.shared.runningApplications {
            for n in [a.localizedName, a.bundleURL?.deletingPathExtension().lastPathComponent].compactMap({ $0 }) {
                names.insert(normalized(n))
            }
        }
        return names
    }

    /// App sở hữu thư mục trong Application Support có đang chạy không (theo tên app hoặc file khoá của Chromium).
    static func isOwnerRunning(_ url: URL, running: Set<String>) -> Bool {
        let base = appSupport.path + "/"
        guard url.path.hasPrefix(base) else { return false }
        let comps = url.path.dropFirst(base.count).split(separator: "/").map(String.init)
        guard let first = comps.first else { return false }
        var names = [first]
        if first.hasSuffix("Data") { names.append(String(first.dropLast(4))) }
        if comps.count > 2 { names += [comps[1], first + comps[1]] }
        if names.contains(where: { running.contains(normalized($0)) }) { return true }
        var dir = appSupport
        for c in comps.dropLast() {
            dir.appendPathComponent(c)
            // SingletonLock là symlink dạng "<tên máy>-<pid>".
            if let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: dir.appendingPathComponent("SingletonLock").path),
               let pid = dest.split(separator: "-").last.flatMap({ Int32($0) }), pid > 0, kill(pid, 0) == 0 { return true }
        }
        return false
    }

    // MARK: Build & model

    struct BuildDir { let url: URL; let project: URL; let label: String }

    static func rebuildableDirs() -> [BuildDir] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        let skipNames: Set<String> = ["node_modules", ".git", ".venv", "venv"]
        let root = path("Projects")
        var out: [BuildDir] = []
        var stack: [(URL, Int, URL?)] = [(root, 0, nil)]
        while let (dir, depth, parentRepo) = stack.popLast() {
            guard let kids = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys),
                                                                          options: [.skipsPackageDescendants]) else { continue }
            let names = Set(kids.map { $0.lastPathComponent })
            let repo = names.contains(".git") ? dir : parentRepo
            let gradle = names.contains("build.gradle") || names.contains("build.gradle.kts")
            for k in kids {
                let name = k.lastPathComponent
                guard let v = try? k.resourceValues(forKeys: keys), v.isDirectory == true, v.isSymbolicLink != true,
                      !skipNames.contains(name) else { continue }
                let match: Bool
                switch name {
                case "Pods": match = names.contains("Podfile")
                case "build", ".cxx": match = gradle
                case ".gradle": match = gradle || names.contains("settings.gradle") || names.contains("settings.gradle.kts")
                case ".next": match = names.contains("package.json")
                case ".dart_tool": match = names.contains("pubspec.yaml")
                case ".cocoapods": match = true
                default: match = false
                }
                if match {
                    let project = repo ?? dir
                    let rel = k.pathComponents.dropFirst(project.pathComponents.count).joined(separator: "/")
                    out.append(BuildDir(url: k, project: project, label: "\(project.lastPathComponent) › \(rel)"))
                } else if depth < 7 && !name.hasPrefix(".") {
                    stack.append((k, depth + 1, repo))
                }
            }
        }
        return out
    }

    /// true: git bỏ qua thư mục này; false: đang được commit; nil: không xác định được.
    static func gitIgnored(_ b: BuildDir) -> Bool? {
        guard exists(b.project.appendingPathComponent(".git")) else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", b.project.path, "check-ignore", "-q", b.url.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        switch p.terminationStatus {
        case 0: return true
        case 1: return false
        default: return nil
        }
    }

    static func rebuildable() -> ScanResult {
        var r = ScanResult()
        let cutoff = Date().addingTimeInterval(-30 * 86400)
        for b in rebuildableDirs() {
            let ignored = gitIgnored(b)
            if ignored == false { continue }
            guard var i = item(b.url, selected: false, minSize: 10 * MB, label: b.label) else { continue }
            let last = [b.project, b.url, b.project.appendingPathComponent(".git/index"),
                        b.project.appendingPathComponent(".git/logs/HEAD")].compactMap { modDate($0) }.max() ?? Date()
            i.date = last
            i.selected = ignored == true && last < cutoff
            var hint = last < cutoff ? "Project không đụng tới hơn 30 ngày" : "Project đang làm, xoá thì phải build/cài lại"
            if b.url.lastPathComponent == "build" { hint += " · Có thể chứa APK/AAB đã build" }
            i.hint = hint
            r.items.append(i)
        }
        for (rel, label) in [(".ollama/models", "Model Ollama (tất cả)"), (".rembg/models", "Model rembg"),
                             (".lmstudio/models", "Model LM Studio")] {
            if var i = item(path(rel), selected: false, minSize: 10 * MB, label: label) {
                i.hint = "Tải lại được, nhưng nặng"
                r.items.append(i)
            }
        }
        return r
    }

    static func trash() -> ScanResult {
        let dir = path(".Trash")
        guard let kids = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: []) else {
            return ScanResult(note: "macOS chặn đọc Thùng rác nên không tính được dung lượng (vẫn bấm Dọn sạch được). " + fullDiskHint)
        }
        return ScanResult(items: kids.filter { $0.lastPathComponent != ".DS_Store" }
                                     .compactMap { item($0, selected: false, minSize: 0) })
    }
}

// MARK: - App model

@MainActor
final class AppModel: ObservableObject {
    @Published var categories: [JunkCategory] = CategoryKind.allCases.map { JunkCategory(kind: $0) }
    @Published var selection: Pane? = .overview
    @Published var scanningKind: CategoryKind?
    @Published var scanning = false
    @Published var cleaning = false
    @Published var message: Banner?
    @Published var disk: DiskInfo? = JunkScanner.disk()

    var cleanable: [JunkCategory] { categories.filter { $0.kind != .trash } }
    var totalFound: Int64 { cleanable.reduce(0) { $0 + $1.totalSize } }
    var totalSelected: Int64 { cleanable.reduce(0) { $0 + $1.selectedSize } }
    var selectedCount: Int { cleanable.reduce(0) { $0 + $1.items.filter { $0.selected }.count } }
    var busy: Bool { scanning || cleaning }

    func index(_ k: CategoryKind) -> Int { categories.firstIndex { $0.kind == k }! }

    func scan(only kinds: [CategoryKind] = CategoryKind.allCases) {
        guard !scanning else { return }
        scanning = true
        for k in kinds { let i = index(k); categories[i].items = []; categories[i].note = nil; categories[i].scanned = false }
        Task {
            for k in kinds {
                scanningKind = k
                let res = await Task.detached(priority: .userInitiated) { JunkScanner.scan(k) }.value
                let i = index(k)
                categories[i].items = res.items.sorted { $0.size > $1.size }
                categories[i].note = res.note
                categories[i].scanned = true
            }
            scanningKind = nil
            scanning = false
            disk = JunkScanner.disk()
        }
    }

    func setAll(_ k: CategoryKind, _ on: Bool) {
        let i = index(k)
        for j in categories[i].items.indices { categories[i].items[j].selected = on }
    }

    func clean() {
        let targets = cleanable.flatMap { $0.items.filter { $0.selected } }
        guard !targets.isEmpty else { return }
        cleaning = true
        message = nil
        Task {
            let (ok, moved, fails) = await Task.detached(priority: .userInitiated) { () -> (Int, Int64, [String]) in
                var ok = 0, moved: Int64 = 0, fails: [String] = []
                let running = JunkScanner.runningAppNames()
                for it in targets {
                    if JunkScanner.isOwnerRunning(it.url, running: running) { fails.append(it.name + " (app đang mở)"); continue }
                    do { try FileManager.default.trashItem(at: it.url, resultingItemURL: nil); ok += 1; moved += it.size }
                    catch { fails.append(it.name) }
                }
                return (ok, moved, fails)
            }.value
            for i in categories.indices {
                categories[i].items.removeAll { !FileManager.default.fileExists(atPath: $0.url.path) }
            }
            cleaning = false
            var msg = "Đã chuyển \(ok) mục (\(fmtSize(moved))) vào Thùng rác. Dọn sạch Thùng rác để lấy lại dung lượng."
            if !fails.isEmpty {
                msg += " Không chuyển được \(fails.count) mục (đang bị dùng hoặc bị macOS bảo vệ): " + fails.prefix(5).joined(separator: ", ")
                if fails.count > 5 { msg += "…" }
            }
            message = Banner(text: msg, warning: !fails.isEmpty)
            scan(only: [.trash])
        }
    }

    func emptyTrash() {
        var err: NSDictionary?
        NSAppleScript(source: "tell application \"Finder\" to empty trash")?.executeAndReturnError(&err)
        if let err = err {
            message = Banner(text: "Không dọn được Thùng rác: \(err[NSAppleScript.errorMessage] ?? "lỗi không rõ"). Hãy cho phép MeraClean điều khiển Finder trong System Settings › Privacy & Security › Automation.", warning: true)
        } else {
            message = Banner(text: "Đã dọn sạch Thùng rác.")
        }
        scan(only: [.trash])
    }
}

// MARK: - Views

@main
struct MeraCleanApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup("MeraClean") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 600)
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                    model.scan()
                }
        }
        .windowToolbarStyle(.unified)
    }
}

struct IconBadge: View {
    let icon: String
    let color: Color
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundColor(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(color.gradient))
    }
}

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmClean = false

    var status: String {
        if model.cleaning { return "Đang dọn…" }
        if model.scanning { return "Đang quét \(model.scanningKind?.title ?? "")…" }
        return "Tìm thấy \(fmtSize(model.totalFound)) có thể dọn"
    }

    var body: some View {
        // Sidebar phải luôn hiện nên dùng HStack cố định, không dùng NavigationSplitView:
        // nó cho thu gọn sidebar và tự bóp độ rộng khi cửa sổ nhỏ.
        HStack(spacing: 0) {
            Sidebar().frame(width: 270)
            Divider().ignoresSafeArea()
            // GeometryReader chặn chiều cao của phần chi tiết lan ra ngoài. Nếu bỏ, nội dung cao hơn
            // cửa sổ sẽ đẩy cả sidebar trượt khỏi màn hình.
            GeometryReader { geo in
                VStack(spacing: 0) {
                    if let b = model.message { BannerView(banner: b) { model.message = nil } }
                    switch model.selection ?? .overview {
                    case .overview: OverviewView()
                    case .category(let k): CategoryDetail(kind: k)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if model.selection != .category(.trash) { cleanBar }
            }
            .animation(.easeOut(duration: 0.2), value: model.message)
        }
        .navigationTitle("MeraClean")
        .navigationSubtitle(status)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { model.scan() } label: { Label("Quét lại", systemImage: "arrow.clockwise") }
                    .help("Quét lại tất cả")
                    .disabled(model.busy)
            }
        }
        .alert("Chuyển \(model.selectedCount) mục vào Thùng rác?", isPresented: $confirmClean) {
            Button("Dọn \(fmtSize(model.totalSelected))", role: .destructive) { model.clean() }
            Button("Huỷ", role: .cancel) {}
        } message: {
            Text("Mọi thứ được chuyển vào Thùng rác, anh vẫn khôi phục lại được.")
        }
    }

    var cleanBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.selectedCount == 0 ? "Chưa chọn mục nào" : "Đã chọn \(fmtSize(model.totalSelected))")
                        .font(.headline)
                    Text(model.selectedCount == 0 ? "Tick vào các mục muốn dọn" : "\(model.selectedCount) mục · sẽ được chuyển vào Thùng rác")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if model.cleaning { ProgressView().controlSize(.small) }
                Button { confirmClean = true } label: {
                    Label("Dọn dẹp", systemImage: "sparkles").frame(minWidth: 110)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(model.busy || model.selectedCount == 0)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(.bar)
    }
}

// MARK: Sidebar

struct Sidebar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        List(selection: $model.selection) {
            Label { Text("Tổng quan") } icon: { IconBadge(icon: "sparkles", color: .accentColor) }
                .padding(.vertical, 2)
                .tag(Pane.overview)
            Section("Dọn dẹp") {
                ForEach(model.cleanable) { row($0) }
            }
            Section("Khác") {
                row(model.categories[model.index(.trash)])
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let d = model.disk { DiskSummary(disk: d).padding(12) }
        }
    }

    func row(_ cat: JunkCategory) -> some View {
        HStack(spacing: 8) {
            IconBadge(icon: cat.kind.icon, color: cat.kind.color)
            Text(cat.kind.title).lineLimit(1)
            Spacer(minLength: 4)
            if model.scanningKind == cat.kind {
                ProgressView().controlSize(.mini)
            } else if cat.scanned {
                if cat.items.isEmpty && cat.note != nil {
                    Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                        .help("Chưa có quyền đọc")
                } else if cat.totalSize > 0 {
                    Text(fmtSize(cat.totalSize)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
        .tag(Pane.category(cat.kind))
    }
}

struct DiskSummary: View {
    let disk: DiskInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "internaldrive").foregroundStyle(.secondary)
                Text(disk.name).font(.caption.weight(.semibold))
                Spacer()
            }
            ProgressView(value: Double(disk.used), total: Double(max(disk.total, 1)))
                .progressViewStyle(.linear)
                .tint(disk.free < disk.total / 10 ? .red : .accentColor)
            Text("Còn trống \(fmtSize(disk.free)) / \(fmtSize(disk.total))")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.5)))
    }
}

// MARK: Overview

struct OverviewView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                hero
                VStack(alignment: .leading, spacing: 12) {
                    Text("Các nhóm").font(.title3.weight(.semibold))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                        ForEach(model.categories) { cat in
                            CategoryCard(cat: cat, scanning: model.scanningKind == cat.kind) {
                                model.selection = .category(cat.kind)
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    var hero: some View {
        HStack(alignment: .center, spacing: 28) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Có thể giải phóng").font(.headline).opacity(0.85)
                Text(model.scanning && model.totalFound == 0 ? "Đang quét…" : fmtSize(model.totalFound))
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(model.scanning ? "Đang quét \(model.scanningKind?.title.lowercased() ?? "")…"
                                    : "Đã chọn \(fmtSize(model.totalSelected)) · \(model.selectedCount) mục")
                    .font(.callout).opacity(0.85)
            }
            Spacer(minLength: 0)
            if let d = model.disk {
                VStack(alignment: .leading, spacing: 8) {
                    Label(d.name, systemImage: "internaldrive").font(.callout.weight(.semibold))
                    DiskBar(disk: d, cleanable: model.totalSelected).frame(height: 10)
                    HStack(spacing: 12) {
                        legend(.white, "Đã dùng \(fmtSize(d.used))")
                        legend(.yellow, "Dọn được \(fmtSize(model.totalSelected))")
                    }
                    .font(.caption)
                    Text("Còn trống \(fmtSize(d.free)) trên \(fmtSize(d.total))").font(.caption).opacity(0.85)
                }
                .frame(maxWidth: 300)
            }
        }
        .foregroundColor(.white)
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.24, green: 0.42, blue: 0.98), Color(red: 0.49, green: 0.30, blue: 0.93)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }

    func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(c).frame(width: 7, height: 7)
            Text(t)
        }
    }
}

struct DiskBar: View {
    let disk: DiskInfo
    let cleanable: Int64

    var body: some View {
        GeometryReader { g in
            let total = Double(max(disk.total, 1))
            let used = g.size.width * Double(disk.used) / total
            let clean = min(used, g.size.width * Double(cleanable) / total)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(.white.opacity(0.9)).frame(width: used)
                Rectangle().fill(.yellow).frame(width: clean).offset(x: used - clean)
            }
            .clipShape(Capsule())
        }
    }
}

struct CategoryCard: View {
    let cat: JunkCategory
    let scanning: Bool
    let action: () -> Void
    @State private var hover = false

    var locked: Bool { cat.items.isEmpty && cat.note != nil }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    IconBadge(icon: cat.kind.icon, color: cat.kind.color, size: 30)
                    Spacer()
                    if scanning {
                        ProgressView().controlSize(.small)
                    } else if locked {
                        Image(systemName: "lock.fill").foregroundStyle(.secondary)
                    } else if cat.scanned && cat.items.isEmpty {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(cat.kind.title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    Text(sizeText)
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(cat.items.isEmpty ? .secondary : .primary)
                }
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .shadow(color: .black.opacity(hover ? 0.12 : 0.05), radius: hover ? 6 : 2, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(hover ? cat.kind.color.opacity(0.6) : Color(nsColor: .separatorColor), lineWidth: hover ? 1.5 : 0.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
    }

    var sizeText: String {
        if !cat.scanned { return scanning ? "Đang quét…" : "—" }
        if locked { return "Chưa có quyền" }
        return cat.items.isEmpty ? "Sạch" : fmtSize(cat.totalSize)
    }

    var subtitle: String {
        if !cat.scanned { return scanning ? "Đang tính dung lượng" : "Chờ quét" }
        if locked { return "Cần Full Disk Access" }
        if cat.items.isEmpty { return "Không có gì để dọn" }
        if cat.kind == .trash { return "\(cat.items.count) mục" }
        return "\(cat.items.count) mục · đã chọn \(fmtSize(cat.selectedSize))"
    }
}

// MARK: Category detail

struct CategoryDetail: View {
    @EnvironmentObject var model: AppModel
    let kind: CategoryKind

    var body: some View {
        let i = model.index(kind)
        let cat = model.categories[i]
        VStack(alignment: .leading, spacing: 0) {
            header(cat)
            if let note = cat.note { noteView(note).padding(.horizontal, 24).padding(.bottom, 12) }
            Divider()
            if !cat.scanned {
                placeholder { ProgressView("Đang quét…") }
            } else if cat.items.isEmpty {
                placeholder {
                    VStack(spacing: 10) {
                        Image(systemName: cat.note != nil ? "lock.shield" : "checkmark.seal.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(cat.note != nil ? Color.orange : Color.green)
                        Text(cat.note != nil ? "Chưa đọc được nhóm này" : (kind == .trash ? "Thùng rác trống" : "Sạch rồi!"))
                            .font(.title3.weight(.semibold))
                        Text(cat.note != nil ? "Cấp quyền rồi bấm Quét lại." : "Không có gì để dọn ở đây.")
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                if kind != .trash { selectAllBar(cat) }
                List {
                    ForEach($model.categories[i].items) { $item in
                        ItemRow(item: $item, checkable: kind != .trash)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
    }

    func header(_ cat: JunkCategory) -> some View {
        HStack(alignment: .top, spacing: 16) {
            IconBadge(icon: kind.icon, color: kind.color, size: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(kind.title).font(.title2.weight(.bold))
                Text(kind.info).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 16)
            VStack(alignment: .trailing, spacing: 6) {
                if cat.scanned && !cat.items.isEmpty {
                    Text(fmtSize(cat.totalSize))
                        .font(.system(.title2, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                    Text("\(cat.items.count) mục").font(.caption).foregroundStyle(.secondary)
                }
                if kind == .trash { TrashButton() }
            }
        }
        .padding(24)
    }

    func noteView(_ note: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.shield.fill").foregroundStyle(.orange)
            Text(note).font(.callout)
            Spacer(minLength: 8)
            Button("Mở Cài đặt") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
            }
            .controlSize(.small)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.12)))
    }

    func selectAllBar(_ cat: JunkCategory) -> some View {
        let n = cat.items.filter { $0.selected }.count
        return HStack {
            Toggle(isOn: Binding(get: { n == cat.items.count }, set: { model.setAll(kind, $0) })) {
                Text(n == 0 ? "Chọn tất cả" : "Đã chọn \(n)/\(cat.items.count) · \(fmtSize(cat.selectedSize))")
            }
            .toggleStyle(.checkbox)
            Spacer()
            Text("Sắp xếp theo dung lượng").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
    }

    func placeholder<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        VStack { Spacer(); content(); Spacer() }.frame(maxWidth: .infinity)
    }
}

struct BannerView: View {
    let banner: Banner
    let close: () -> Void

    var body: some View {
        let tint: Color = banner.warning ? .orange : .green
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: banner.warning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill").foregroundStyle(tint)
            Text(banner.text).font(.callout)
            Spacer(minLength: 8)
            Button(action: close) { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(tint.opacity(0.3), lineWidth: 0.5))
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

struct TrashButton: View {
    @EnvironmentObject var model: AppModel
    @State private var confirm = false
    var body: some View {
        Button(role: .destructive) { confirm = true } label: { Label("Dọn sạch Thùng rác", systemImage: "trash.slash") }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(model.busy)
            .alert("Xoá vĩnh viễn mọi thứ trong Thùng rác?", isPresented: $confirm) {
                Button("Xoá vĩnh viễn", role: .destructive) { model.emptyTrash() }
                Button("Huỷ", role: .cancel) {}
            } message: {
                Text("Không thể hoàn tác.")
            }
    }
}

struct ItemRow: View {
    @Binding var item: JunkItem
    let checkable: Bool
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            if checkable { Toggle("", isOn: $item.selected).labelsHidden() }
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).lineLimit(1).truncationMode(.middle)
                Text(pretty(item.url)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                if let h = item.hint { Text(h).font(.caption).foregroundStyle(.orange).lineLimit(1) }
            }
            Spacer(minLength: 12)
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: {
                Image(systemName: "arrow.up.forward.app")
            }
            .buttonStyle(.borderless)
            .help("Hiện trong Finder")
            .opacity(hover ? 1 : 0)
            if let d = item.date {
                Text(d.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(width: 90, alignment: .trailing)
            }
            Text(fmtSize(item.size))
                .font(.body.weight(.medium)).monospacedDigit()
                .frame(width: 80, alignment: .trailing)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { if checkable { item.selected.toggle() } }
        .onHover { hover = $0 }
        .opacity(checkable && !item.selected ? 0.6 : 1)
    }
}
