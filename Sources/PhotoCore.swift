import Foundation
import AppKit

// MARK: - 文件类型

enum FileKind: String {
    case raw
    case jpg
    case xmp
}

extension FileKind {
    /// 覆盖主流相机 RAW 格式（整合 photo_workflow.py 的 CR3 与 photo_workflow1.py 的全格式）
    static let rawSuffixes: Set<String> = [
        "cr2", "cr3",                 // Canon
        "nef", "nrw",                 // Nikon
        "arw", "srf", "sr2",          // Sony
        "raf",                        // Fujifilm
        "orf",                        // Olympus / OM System
        "rw2",                        // Panasonic
        "pef",                        // Pentax
        "srw",                        // Samsung
        "dng", "raw",                 // 通用
    ]
    static let jpgSuffixes: Set<String> = ["jpg", "jpeg"]

    static func classify(_ name: String) -> FileKind? {
        let ext = (name as NSString).pathExtension.lowercased()
        if ext == "xmp" { return .xmp }
        if rawSuffixes.contains(ext) { return .raw }
        if jpgSuffixes.contains(ext) { return .jpg }
        return nil
    }
}

/// 工具自身生成的目录：遍历时必须跳过，避免重复整理自己的输出。
enum GeneratedDir {
    static let names: Set<String> = [
        // photo_workflow1.py
        "无同名JPG的RAW", "全部RAW", "当前目录同名JPG的RAW",
        "所有目录同名JPG的RAW", "当前目录JPG", "所有目录JPG",
        // photo_workflow.py
        "无匹配JPG的CR3文件", "全部CR3文件", "有匹配JPG的CR3文件",
        "所有匹配JPG的CR3文件", "当前文件夹JPG照片", "所有文件夹JPG照片",
        // 摄影小工具.py / move_unused_raw.py
        "unused_raw_files", "all_raw_files", "matched_raw_files",
    ]
    static let logFileName = "操作日志.jsonl"
}

// MARK: - 任务定义

enum TaskGroup: String, CaseIterable, Identifiable {
    case raw
    case jpg
    case cleanup

    var id: String { rawValue }
    var title: String {
        switch self {
        case .raw: return "RAW 整理"
        case .jpg: return "JPG 整理"
        case .cleanup: return "清理（移到废纸篓）"
        }
    }
}

/// 整理操作：只描述「做什么」，处理范围（是否含子文件夹）由全局开关决定，不再枚举组合。
enum PhotoTask: String, CaseIterable, Identifiable {
    case matchedRaw
    case allRaw
    case unmatchedRaw
    case jpg
    case deleteUnmatchedRaw
    case deleteOrphanJpg
    case deleteAllJpg
    case deleteCr3

    var id: String { rawValue }

    var group: TaskGroup {
        switch self {
        case .unmatchedRaw, .allRaw, .matchedRaw: return .raw
        case .jpg: return .jpg
        case .deleteUnmatchedRaw, .deleteOrphanJpg, .deleteAllJpg, .deleteCr3: return .cleanup
        }
    }

    var title: String {
        switch self {
        case .unmatchedRaw:         return "移出无同名 JPG 的 RAW"
        case .allRaw:               return "汇总全部 RAW"
        case .matchedRaw:           return "移出有同名 JPG 的 RAW"
        case .jpg:                  return "汇总全部JPG"
        case .deleteUnmatchedRaw:   return "删除无同名 JPG 的 RAW"
        case .deleteOrphanJpg:      return "删除无同名 RAW 的 JPG"
        case .deleteCr3:            return "删除 CR3 及同名 XMP"
        case .deleteAllJpg:         return "删除所有 JPG"
        }
    }

    var icon: String {
        switch self {
        case .unmatchedRaw:         return "arrow.right.circle"
        case .allRaw:               return "square.stack.3d.up"
        case .matchedRaw:           return "arrow.right.circle.fill"
        case .jpg:                  return "square.on.square"
        case .deleteUnmatchedRaw:   return "trash"
        case .deleteOrphanJpg:      return "trash.circle"
        case .deleteCr3:            return "trash.square"
        case .deleteAllJpg:         return "trash.fill"
        }
    }

    func detail(includeSubfolders: Bool) -> String {
        let scope = includeSubfolders ? "递归处理当前文件夹及其所有子文件夹" : "只处理当前文件夹（不含子文件夹）"
        switch self {
        case .unmatchedRaw:
            return "\(scope)：把没有同名 JPG 的 RAW 移到各自所在文件夹下的「无同名JPG的RAW」子目录。"
        case .allRaw:
            return "\(scope)：把找到的 RAW 复制一份到根目录的「全部RAW」，原文件保留不动。"
        case .matchedRaw:
            return "\(scope)：把有同名 JPG 的 RAW 移到目标目录。"
        case .jpg:
            return "\(scope)：把 JPG 移到目标目录。"
        case .deleteUnmatchedRaw:
            return "\(scope)：把没有同名 JPG 的 RAW 移到系统废纸篓（不是永久删除，可从废纸篓找回，也可在本软件撤销）。"
        case .deleteCr3:
            return "\(scope)：将全部 CR3 和同目录下主文件名相同的 XMP 移到废纸篓，不区分大小写。保留其他 RAW、JPG 和无关 XMP。"
        case .deleteAllJpg:
            return "\(scope)：将所有 JPG 和 JPEG 移到系统废纸篓，包括有同名 RAW 的照片。保留 RAW，跳过隐藏项目和软件生成的目录。"
        case .deleteOrphanJpg:
            return "\(scope)：把没有同名 RAW 的 JPG 移到系统废纸篓（不是永久删除，可从废纸篓找回，也可在本软件撤销）。"
        }
    }

    /// 范围说明文字，跟随全局开关变化
    func scopeText(includeSubfolders: Bool) -> String {
        includeSubfolders ? "包括子文件夹（递归）" : "仅当前文件夹（不含子文件夹）"
    }

    var actionText: String {
        switch self {
        case .allRaw: return "复制"
        case .deleteUnmatchedRaw, .deleteOrphanJpg, .deleteAllJpg, .deleteCr3: return "删除"
        default: return "移动"
        }
    }

    /// 是否为「移到废纸篓」的删除类任务（危险操作，需要红色确认）
    var isTrashTask: Bool {
        switch self {
        case .deleteUnmatchedRaw, .deleteOrphanJpg, .deleteAllJpg, .deleteCr3: return true
        default: return false
        }
    }

    /// 目标目录名：部分任务随范围开关切换，保持与旧版本目录名兼容
    func targetDirName(includeSubfolders: Bool) -> String {
        switch self {
        case .unmatchedRaw: return "无同名JPG的RAW"
        case .allRaw:       return "全部RAW"
        case .matchedRaw:   return includeSubfolders ? "所有目录同名JPG的RAW" : "当前目录同名JPG的RAW"
        case .jpg:          return includeSubfolders ? "所有目录JPG" : "当前目录JPG"
        case .deleteUnmatchedRaw, .deleteOrphanJpg, .deleteAllJpg, .deleteCr3: return "系统废纸篓"
        }
    }

    /// 目标目录是否在根目录下统一存放（false 表示每个源目录各放一个）
    var usesRootTarget: Bool {
        switch self {
        case .unmatchedRaw, .deleteUnmatchedRaw, .deleteOrphanJpg, .deleteAllJpg, .deleteCr3: return false
        default: return true
        }
    }
}

// MARK: - 数据模型

private struct SafetyError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct FileStamp: Codable, Hashable {
    let device: UInt64
    let inode: UInt64
    let size: UInt64
    let modified: Date

    init(_ url: URL) throws {
        let a = try FileManager.default.attributesOfItem(atPath: url.path)
        guard a[.type] as? FileAttributeType == .typeRegular,
              let dev = a[.systemNumber] as? NSNumber,
              let id = a[.systemFileNumber] as? NSNumber,
              let bytes = a[.size] as? NSNumber,
              let date = a[.modificationDate] as? Date else {
            throw SafetyError("无法验证照片身份")
        }
        device = dev.uint64Value
        inode = id.uint64Value
        size = bytes.uint64Value
        modified = date
    }
}

struct FileSnapshot: Hashable {
    let stamp: FileStamp
    let url: URL
    let name: String
    let stem: String
    let kind: FileKind
}

private extension URL {
    var sidecarStem: String { deletingPathExtension().lastPathComponent.lowercased() }
}

struct DirSnapshot {
    let url: URL
    let relativePath: String
    let rawFiles: [FileSnapshot]
    let jpgFiles: [FileSnapshot]
    let xmpFiles: [FileSnapshot]

    var cr3WithSidecars: [FileSnapshot] {
        var sidecars = Dictionary(grouping: xmpFiles) { $0.url.sidecarStem }
        var files: [FileSnapshot] = []
        for raw in rawFiles where raw.url.pathExtension.lowercased() == "cr3" {
            files.append(raw)
            files += sidecars.removeValue(forKey: raw.url.sidecarStem) ?? []
        }
        return files
    }
    let matchedRaw: [FileSnapshot]
    let unmatchedRaw: [FileSnapshot]
    let orphanJpg: [FileSnapshot]
}

struct LibraryStats {
    var dirCount = 0
    var rawCount = 0
    var jpgCount = 0
    var matchedRawCount = 0
    var unmatchedRawCount = 0
    var orphanJpgCount = 0
}

struct PreviewItem: Identifiable {
    let source: URL
    let target: URL
    let sourceDir: URL
    let isCopy: Bool
    var id: String { source.path }

    var sourceName: String { source.lastPathComponent }
    var targetRelativePath: String { target.lastPathComponent }
}

struct LogRecord: Codable, Identifiable {
    let tx: String
    let type: String          // mkdir / move / copy
    let src: String
    let dst: String
    var stamp: FileStamp?
    var time: Date?

    var id: String { tx + "|" + type + "|" + src + "|" + dst }

    enum CodingKeys: String, CodingKey { case tx, type, src, dst, time, stamp }

    init(tx: String, type: String, src: String = "", dst: String = "", time: Date? = Date()) {
        self.tx = tx
        self.type = type
        self.src = src
        self.dst = dst
        self.time = time
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tx = try c.decode(String.self, forKey: .tx)
        type = try c.decode(String.self, forKey: .type)
        src = try c.decodeIfPresent(String.self, forKey: .src) ?? ""
        dst = try c.decodeIfPresent(String.self, forKey: .dst) ?? ""
        stamp = try c.decodeIfPresent(FileStamp.self, forKey: .stamp)
        time = try c.decodeIfPresent(Date.self, forKey: .time)
    }
}

struct OperationResult: Identifiable {
    let id = UUID()
    var succeeded = 0
    var failed = 0
    var failureDetails: [String] = []
    var targetURL: URL?
    var noFilesHint = false
    var isTrash = false
}

struct UndoResult: Identifiable {
    let id = UUID()
    var restored = 0
    var renamed = 0
    var failed = 0
    var failureDetails: [String] = []
    var trashedRestored = 0   // 其中从废纸篓搬回的数量
    var tx: String?
}

struct TransactionSummary: Identifiable {
    let tx: String
    let time: Date?
    let moveCount: Int
    let copyCount: Int
    let deleteCount: Int
    var id: String { tx }

    var description: String {
        var parts: [String] = []
        if moveCount > 0 { parts.append("移动 \(moveCount)") }
        if copyCount > 0 { parts.append("复制 \(copyCount)") }
        if deleteCount > 0 { parts.append("删除 \(deleteCount)") }
        return parts.isEmpty ? "操作" : parts.joined(separator: " · ")
    }
}

// MARK: - 核心管理器

final class PhotoManager: ObservableObject {
    @Published var rootURL: URL?
    /// 处理范围：默认包括子文件夹；关闭后所有任务只处理根目录（每个操作独立决定不重复枚举）。
    /// 切换时立即按新范围重算统计，界面数字随勾选框实时刷新。
    @Published var includeSubfolders = true {
        didSet { recalcStats() }
    }
    @Published var stats = LibraryStats()
    @Published var isScanning = false
    @Published var snapshots: [DirSnapshot] = []
    @Published var logs: [LogRecord] = []
    @Published var lastMessage = ""

    private var scanError: String?
    private var movedRaw = Set<String>()
    private var movedJpg = Set<String>()

    private func pairKey(_ url: URL) -> String {
        let stem = url.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespaces).lowercased()
        return url.deletingLastPathComponent().standardizedFileURL.path + "/" + stem
    }
    private var securityScoped = false

    deinit {
        if securityScoped { rootURL?.stopAccessingSecurityScopedResource() }
    }

    // MARK: 目录选择

    func setRoot(_ url: URL) {
        if securityScoped { rootURL?.stopAccessingSecurityScopedResource() }
        securityScoped = url.startAccessingSecurityScopedResource()
        rootURL = url
        rescan()
    }

    // MARK: 扫描

    func rescan() {
        guard let root = rootURL else {
            snapshots = []
            stats = LibraryStats()
            return
        }
        isScanning = true
        defer { isScanning = false }

        scanError = nil
        do { logs = try readLogs() } catch {
            scanError = "操作日志无法读取，请检查后重试。"
            logs = []
        }
        movedRaw.removeAll()
        movedJpg.removeAll()
        // 配对 JPG 进入废纸篓后，保留对原目录 RAW 的清理保护。
        for record in logs where record.type == "move" || record.type == "delete" {
            let original = URL(fileURLWithPath: record.src)
            switch FileKind.classify(original.lastPathComponent) {
            case .raw: movedRaw.insert(pairKey(original))
            case .jpg: movedJpg.insert(pairKey(original))
            case .xmp, nil: break
            }
        }
        let dirs = collectDirs(root: root)
        var result: [DirSnapshot] = []

        for dir in dirs {
            let files = filesIn(dir)
            var raws: [FileSnapshot] = []
            var jpgs: [FileSnapshot] = []
            var xmps: [FileSnapshot] = []
            for file in files {
                switch file.kind {
                case .raw: raws.append(file)
                case .jpg: jpgs.append(file)
                case .xmp: xmps.append(file)
                }
            }
            let jpgStems = Set(jpgs.map { $0.stem })
            let rawStems = Set(raws.map { $0.stem })
            let matched = raws.filter { jpgStems.contains($0.stem) }
            let unmatched = raws.filter { !jpgStems.contains($0.stem) }
            let orphanJpg = jpgs.filter { !rawStems.contains($0.stem) }

            let relative: String
            if dir.path == root.path {
                relative = "（根目录）"
            } else {
                let prefix = root.path + "/"
                relative = dir.path.hasPrefix(prefix) ? String(dir.path.dropFirst(prefix.count)) : dir.lastPathComponent
            }

            result.append(DirSnapshot(
                url: dir,
                relativePath: relative,
                rawFiles: raws,
                jpgFiles: jpgs,
                xmpFiles: xmps,
                matchedRaw: matched,
                unmatchedRaw: unmatched,
                orphanJpg: orphanJpg
            ))
        }

        snapshots = result
        recalcStats()
        if let scanError { lastMessage = scanError }
    }

    /// 按当前范围（含/不含子文件夹）重新聚合概览统计。
    /// 勾选框切换、扫描完成后都会调用，确保统计数字与处理范围一致。
    private func recalcStats() {
        guard let root = rootURL else {
            stats = LibraryStats()
            return
        }
        let dirs = scopedDirs(root: root)
        var s = LibraryStats()
        s.dirCount = dirs.count
        for dir in dirs {
            s.rawCount += dir.rawFiles.count
            s.jpgCount += dir.jpgFiles.count
            s.matchedRawCount += dir.matchedRaw.count
            s.unmatchedRawCount += dir.unmatchedRaw.count
            s.orphanJpgCount += dir.orphanJpg.count
        }
        stats = s
    }

    private func collectDirs(root: URL) -> [URL] {
        var dirs: [URL] = []
        let fm = FileManager.default

        func walk(_ dir: URL) {
            dirs.append(dir)
            guard let entries = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { scanError = "无法读取目录 " + dir.path; return }

            for entry in entries {
                let isDir = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                guard isDir else { continue }
                let name = entry.lastPathComponent
                guard !GeneratedDir.names.contains(name) else { continue }
                guard !name.hasPrefix(".") else { continue }
                walk(entry)
            }
        }

        walk(root)
        return dirs
    }

    private func filesIn(_ dir: URL) -> [FileSnapshot] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { scanError = "无法读取目录 " + dir.path; return [] }

        var files: [FileSnapshot] = []
        for entry in entries {

            let name = entry.lastPathComponent
            guard let kind = FileKind.classify(name) else { continue }
            let stem = (name as NSString).deletingPathExtension
                .trimmingCharacters(in: .whitespaces).lowercased()
            guard let stamp = try? FileStamp(entry) else {
                scanError = "无法验证文件 " + entry.path
                continue
            }
            files.append(FileSnapshot(stamp: stamp, url: entry, name: name, stem: stem, kind: kind))
        }
        return files
    }

    // MARK: 预览

    /// 按当前范围开关返回待处理的目录：关闭时只保留根目录。
    private func scopedDirs(root: URL) -> [DirSnapshot] {
        includeSubfolders ? snapshots : snapshots.filter { $0.url.path == root.path }
    }

    func preview(for task: PhotoTask) -> [PreviewItem] {
        guard let root = rootURL else { return [] }
        let dirs = scopedDirs(root: root)
        let targetName = task.targetDirName(includeSubfolders: includeSubfolders)
        var items: [PreviewItem] = []

        switch task {
        case .unmatchedRaw:
            for dir in dirs {
                let targetDir = dir.url.appendingPathComponent(targetName, isDirectory: true)
                for file in dir.unmatchedRaw {
                    items.append(PreviewItem(
                        source: file.url,
                        target: targetDir.appendingPathComponent(file.name),
                        sourceDir: dir.url,
                        isCopy: false
                    ))
                }
            }

        case .allRaw, .matchedRaw, .jpg:
            let targetDir = root.appendingPathComponent(targetName, isDirectory: true)
            for dir in dirs {
                let files: [FileSnapshot]
                switch task {
                case .allRaw:     files = dir.rawFiles
                case .matchedRaw: files = dir.matchedRaw
                default:          files = dir.jpgFiles
                }
                for file in files {
                    items.append(PreviewItem(
                        source: file.url,
                        target: targetDir.appendingPathComponent(file.name),
                        sourceDir: dir.url,
                        isCopy: task == .allRaw
                    ))
                }
            }

        case .deleteUnmatchedRaw, .deleteOrphanJpg, .deleteAllJpg, .deleteCr3:
            for dir in dirs {
                let files: [FileSnapshot]
                if task == .deleteCr3 {
                    files = dir.cr3WithSidecars
                } else if task == .deleteAllJpg {
                    files = dir.jpgFiles
                } else if task == .deleteUnmatchedRaw {
                    files = dir.unmatchedRaw.filter { !movedJpg.contains(pairKey($0.url)) }
                } else {
                    files = dir.orphanJpg.filter { !movedRaw.contains(pairKey($0.url)) }
                }
                for file in files {
                    // target 用源文件占位；删除任务不使用 target 做移动，仅用于预览展示
                    items.append(PreviewItem(
                        source: file.url,
                        target: file.url,
                        sourceDir: dir.url,
                        isCopy: false
                    ))
                }
            }
        }

        return items
    }

    func targetURL(for task: PhotoTask) -> URL? {
        guard let root = rootURL else { return nil }
        if task.usesRootTarget {
            return root.appendingPathComponent(
                task.targetDirName(includeSubfolders: includeSubfolders),
                isDirectory: true
            )
        }
        return nil
    }

    // MARK: 执行

    func run(_ task: PhotoTask) -> OperationResult {
        guard rootURL != nil else {
            var r = OperationResult()
            r.failureDetails.append("尚未选择文件夹")
            r.failed = 1
            return r
        }

        let confirmed = planStamps(task)
        rescan()
        let items = preview(for: task)
        var result = OperationResult()
        result.isTrash = task.isTrashTask
        if let issue = scanError ?? (confirmed != planStamps(task) ? "文件或配对已变化，已刷新清单，请重新确认。" : nil) {
            result.failed = 1
            result.failureDetails.append(issue)
            lastMessage = issue
            return result
        }
        guard !items.isEmpty else {
            result.noFilesHint = true
            result.targetURL = targetURL(for: task)
            lastMessage = "没有文件需要处理"
            return result
        }

        let tx = UUID().uuidString
        let fm = FileManager.default
        do {
            try saveLogs(logs)
            var lastTrashedCr3: URL?
            for item in items {
                let src = item.source
                var destination: URL?
                do {
                    guard try FileStamp(src) == confirmed[src], insideRoot(src) else {
                        throw SafetyError("文件已变化，请重新扫描")
                    }
                    let dst: URL
                    let type: String
                    if task.isTrashTask {
                        if task == .deleteCr3 {
                            let ext = src.pathExtension.lowercased()
                            guard ext == "cr3" || (ext == "xmp" &&
                                lastTrashedCr3?.deletingLastPathComponent() == src.deletingLastPathComponent() &&
                                lastTrashedCr3?.sidecarStem == src.sidecarStem) else {
                                throw SafetyError("文件不是 CR3 或对应的 XMP，已停止")
                            }
                        } else if task == .deleteAllJpg {
                            guard FileKind.classify(src.lastPathComponent) == .jpg else {
                                throw SafetyError("清单中含非 JPG 文件，已停止")
                            }
                        } else {
                            // 大批量操作期间，前面的文件可能已经处理了很久。
                            let neighbors = filesIn(item.sourceDir)
                            let counterpart: FileKind = task == .deleteUnmatchedRaw ? .jpg : .raw
                            guard scanError == nil, !neighbors.contains(where: {
                                $0.kind == counterpart && pairKey($0.url) == pairKey(src)
                            }), try FileStamp(src) == confirmed[src] else {
                                throw SafetyError("文件或配对发生变化，请重新确认")
                            }
                        }
                        var trash: NSURL?
                        try fm.trashItem(at: src, resultingItemURL: &trash)
                        guard let actual = trash as URL? else {
                            throw SafetyError("文件已进入废纸篓，无法获取恢复路径，请手动恢复")
                        }
                        dst = actual
                        type = "delete"
                    } else {
                        let dir = item.target.deletingLastPathComponent()
                        guard insideRoot(dir), (try? fm.destinationOfSymbolicLink(atPath: dir.path)) == nil else {
                            throw SafetyError("目标目录不安全")
                        }
                        if !fm.fileExists(atPath: dir.path) {
                            try fm.createDirectory(at: dir, withIntermediateDirectories: false)
                            try appendRecord(LogRecord(tx: tx, type: "mkdir", dst: dir.path))
                        }
                        dst = uniquePath(item.target)
                        type = item.isCopy ? "copy" : "move"
                        if item.isCopy { try fm.copyItem(at: src, to: dst) }
                        else { try fm.moveItem(at: src, to: dst) }
                    }
                    destination = dst
                    var record = LogRecord(tx: tx, type: type, src: src.path, dst: dst.path)
                    record.stamp = try FileStamp(dst)
                    try appendRecord(record)
                    if task == .deleteCr3 && src.pathExtension.lowercased() == "cr3" {
                        lastTrashedCr3 = src
                    }
                    result.succeeded += 1
                } catch {
                    result.failed += 1
                    var detail = src.lastPathComponent + "：" + error.localizedDescription
                    if let dst = destination {
                        do {
                            if item.isCopy { try fm.trashItem(at: dst, resultingItemURL: nil) }
                            else { try fm.moveItem(at: dst, to: src) }
                            detail += "，已回退本项"
                        } catch { detail += "，请手动检查 " + dst.path }
                    }
                    result.failureDetails.append(detail)
                    break
                }
            }
        } catch {
            result.failed = 1
            result.failureDetails.append("日志无法写入，已停止：" + error.localizedDescription)
        }

        result.targetURL = targetURL(for: task)
        let summary = result.failed == 0
            ? "完成：\(task.actionText) \(result.succeeded) 个文件到「\(task.targetDirName(includeSubfolders: includeSubfolders))」（\(task.scopeText(includeSubfolders: includeSubfolders))）"
            : "完成：成功 \(result.succeeded) 个，失败 \(result.failed) 个"
        lastMessage = summary
        rescan()
        return result
    }

    private func planStamps(_ task: PhotoTask) -> [URL: FileStamp] {
        let sources = Set(preview(for: task).map { $0.source })
        var plan: [URL: FileStamp] = [:]
        for dir in snapshots {
            for file in dir.rawFiles + dir.jpgFiles + dir.xmpFiles where sources.contains(file.url) {
                plan[file.url] = file.stamp
            }
        }
        return plan
    }

    private func insideRoot(_ url: URL) -> Bool {
        guard let root = rootURL?.resolvingSymlinksInPath().standardizedFileURL else { return false }
        var existing = url.standardizedFileURL
        while !FileManager.default.fileExists(atPath: existing.path) {
            guard existing.pathComponents.count > 1,
                  (try? FileManager.default.destinationOfSymbolicLink(atPath: existing.path)) == nil else { return false }
            existing.deleteLastPathComponent()
        }
        let resolved = existing.resolvingSymlinksInPath().standardizedFileURL
        return resolved.pathComponents.starts(with: root.pathComponents) && (resolved.path != root.path || existing.path != url.path)
    }

    private func uniquePath(_ path: URL) -> URL {
        guard FileManager.default.fileExists(atPath: path.path) else { return path }
        let ext = path.pathExtension
        let base = path.deletingPathExtension().lastPathComponent
        var index = 1
        while true {
            let name = ext.isEmpty ? "\(base)_\(index)" : "\(base)_\(index).\(ext)"
            let candidate = path.deletingLastPathComponent().appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: candidate.path) else { return candidate }
            index += 1
        }
    }

    // MARK: 事务日志

    private func logFileURL() -> URL? {
        rootURL?.appendingPathComponent(GeneratedDir.logFileName)
    }

    private func readLogs() throws -> [LogRecord] {
        guard let url = logFileURL() else { return [] }
        let fm = FileManager.default
        if (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil {
            throw SafetyError("日志不能是符号链接")
        }
        guard fm.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        return try data.split(separator: 10).map {
            let record = try JSONDecoder().decode(LogRecord.self, from: Data($0))
            guard ["mkdir", "move", "copy", "delete"].contains(record.type),
                  record.dst.hasPrefix("/"), record.type == "mkdir" || record.src.hasPrefix("/") else {
                throw SafetyError("日志记录不完整")
            }
            return record
        }
    }

    private func appendRecord(_ record: LogRecord) throws {
        guard let url = logFileURL() else { throw SafetyError("未选择目录") }
        var line = try JSONEncoder().encode(record)
        line.append(10)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        let offset = try handle.seekToEnd()
        do {
            try handle.write(contentsOf: line)
            try handle.synchronize()
        } catch {
            try handle.truncate(atOffset: offset)
            throw error
        }
        logs.append(record)
    }

    private func saveLogs(_ records: [LogRecord]) throws {
        guard let url = logFileURL() else { throw SafetyError("未选择目录") }
        let encoder = JSONEncoder()
        var data = Data()
        for record in records {
            data.append(try encoder.encode(record))
            data.append(10)
        }
        if FileManager.default.fileExists(atPath: url.path),
           !FileManager.default.isWritableFile(atPath: url.path) {
            throw SafetyError("日志只读，请检查权限")
        }
        try data.write(to: url, options: .atomic)
        logs = records
    }

    func transactionSummaries(limit: Int = 10) -> [TransactionSummary] {
        let records = logs
        var order: [String] = []
        var groups: [String: [LogRecord]] = [:]
        for record in records {
            if groups[record.tx] == nil { order.append(record.tx); groups[record.tx] = [] }
            groups[record.tx]?.append(record)
        }
        return order.reversed().prefix(limit).compactMap { tx in
            guard let group = groups[tx] else { return nil }
            return TransactionSummary(
                tx: tx,
                time: group.first?.time,
                moveCount: group.filter { $0.type == "move" }.count,
                copyCount: group.filter { $0.type == "copy" }.count,
                deleteCount: group.filter { $0.type == "delete" }.count
            )
        }
    }

    var canUndo: Bool { !logs.isEmpty }

    // MARK: 撤销

    func undoLast() -> UndoResult {
        var result = UndoResult()
        let fm = FileManager.default
        defer { rescan() }
        do {
            let records = try readLogs()
            guard let tx = records.last?.tx else {
                lastMessage = "没有可撤销的操作"
                return result
            }
            guard tx == logs.last?.tx else {
                throw SafetyError("最近一次操作已变化，请重新确认")
            }
            result.tx = tx
            try saveLogs(records)
            for index in records.indices.reversed() where records[index].tx == tx {
                let record = records[index]
                let dst = URL(fileURLWithPath: record.dst)
                var remaining = logs
                remaining.remove(at: index)
                do {
                    guard record.type == "delete" || insideRoot(dst) else {
                        throw SafetyError("记录超出当前目录")
                    }
                    if record.type == "mkdir" {
                        guard GeneratedDir.names.contains(dst.lastPathComponent) else {
                            throw SafetyError("未知目录")
                        }
                        if logs.contains(where: {
                            $0.tx == tx && $0.type != "mkdir" &&
                            URL(fileURLWithPath: $0.dst).deletingLastPathComponent().path == dst.path
                        }) { continue }
                        if fm.fileExists(atPath: dst.path) {
                            // rmdir 只删除空目录，避免检查后新到的文件被递归删除。
                            if rmdir(dst.path) == 0 {
                                result.restored += 1
                            } else if errno == ENOTEMPTY {
                                // 用户添加了其他文件，保留目录。
                            } else {
                                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                            }
                        }
                    } else {
                        let src = URL(fileURLWithPath: record.src)
                        guard insideRoot(src), FileKind.classify(src.lastPathComponent) != nil,
                              FileKind.classify(dst.lastPathComponent) != nil,
                              record.type == "delete" || GeneratedDir.names.contains(dst.deletingLastPathComponent().lastPathComponent)
                        else { throw SafetyError("路径与整理记录不符") }
                        guard fm.fileExists(atPath: dst.path) else { throw SafetyError("文件缺失，请放回后重试") }
                        guard let expected = record.stamp else {
                            throw SafetyError("旧版日志缺少文件身份，请手动恢复")
                        }
                        guard try FileStamp(dst) == expected else { throw SafetyError("文件已变化，已保留") }
                        if record.type == "copy" {
                            guard fm.contentsEqual(atPath: src.path, andPath: dst.path) else {
                                throw SafetyError("原件缺失或内容不同，已保留副本")
                            }
                            try fm.trashItem(at: dst, resultingItemURL: nil)
                        } else {
                            let final = uniquePath(src)
                            try fm.createDirectory(at: final.deletingLastPathComponent(), withIntermediateDirectories: true)
                            try fm.moveItem(at: dst, to: final)
                            if final.path != src.path { result.renamed += 1 }
                            if record.type == "delete" { result.trashedRestored += 1 }
                        }
                        result.restored += 1
                    }
                } catch {
                    result.failed += 1
                    result.failureDetails.append(dst.lastPathComponent + "：" + error.localizedDescription)
                    continue
                }
                try saveLogs(remaining)
            }
        } catch {
            result.failed += 1
            result.failureDetails.append("日志读写失败，已停止，请核对文件：" + error.localizedDescription)
        }
        lastMessage = "撤销恢复 \(result.restored) 项，失败 \(result.failed) 项"
        return result
    }
}
