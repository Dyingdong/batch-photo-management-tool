import Foundation

let fm = FileManager.default
let root = URL(fileURLWithPath: NSTemporaryDirectory() + "BPMCoreTest-\(UUID().uuidString)")
try fm.createDirectory(at: root, withIntermediateDirectories: true)

func touch(_ rel: String) {
    let url = root.appendingPathComponent(rel)
    try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    fm.createFile(atPath: url.path, contents: Data("x".utf8))
}
func exists(_ rel: String) -> Bool {
    fm.fileExists(atPath: root.appendingPathComponent(rel).path)
}

// 根目录：A 有 JPG 匹配，B 无匹配，C 大小写不同也算匹配
touch("IMG_A.CR3"); touch("IMG_A.JPG")
touch("IMG_B.CR3")
touch("img_c.cr3"); touch("IMG_C.jpg")
// 子目录：D 无匹配
touch("sub/IMG_D.NEF")
// 一个 JPG 单独存在
touch("sub/SOLO.JPG")

let mgr = PhotoManager()
mgr.setRoot(root)

func check(_ cond: Bool, _ msg: String) {
    print("\(cond ? "PASS" : "FAIL"): \(msg)")
    if !cond { exit(1) }
}

check(mgr.stats.dirCount == 2, "扫描到 2 个文件夹（根目录 + sub），实际 \(mgr.stats.dirCount)")
check(mgr.stats.rawCount == 4, "RAW 共 4 个，实际 \(mgr.stats.rawCount)")
check(mgr.stats.jpgCount == 3, "JPG 共 3 个，实际 \(mgr.stats.jpgCount)")
check(mgr.stats.matchedRawCount == 2, "匹配 RAW 共 2 个（A、C），实际 \(mgr.stats.matchedRawCount)")
check(mgr.stats.unmatchedRawCount == 2, "无匹配 RAW 共 2 个（B、D），实际 \(mgr.stats.unmatchedRawCount)")

// 任务1：移出无匹配 RAW
let plan1 = mgr.preview(for: .unmatchedRaw)
check(plan1.count == 2, "任务1 预览 2 个文件，实际 \(plan1.count)")
let r1 = mgr.run(.unmatchedRaw)
check(r1.succeeded == 2 && r1.failed == 0, "任务1 移动成功 2 个，实际 \(r1.succeeded)/\(r1.failed)")
check(exists("无同名JPG的RAW/IMG_B.CR3"), "IMG_B.CR3 移入根目录的无匹配目录")
check(exists("sub/无同名JPG的RAW/IMG_D.NEF"), "IMG_D.NEF 移入 sub 的无匹配目录")
check(!exists("IMG_B.CR3") && !exists("sub/IMG_D.NEF"), "源文件已移走")

// 撤销
let u1 = mgr.undoLast()
check(u1.restored == 4 && u1.failed == 0, "撤销恢复 4 项（2 移动 + 2 空目录），实际 \(u1.restored)/\(u1.failed)")
check(exists("IMG_B.CR3"), "IMG_B.CR3 撤销后回到根目录")
check(exists("sub/IMG_D.NEF"), "IMG_D.NEF 撤销后回到 sub")

// 任务3：有同名 JPG 的 RAW（范围开关默认开 = 含子文件夹）
check(mgr.includeSubfolders, "范围开关默认包括子文件夹")
let plan3 = mgr.preview(for: .matchedRaw)
check(plan3.count == 2, "任务3 匹配 RAW 2 个（A、C，大小写不敏感），实际 \(plan3.count)")
let r3 = mgr.run(.matchedRaw)
check(r3.succeeded == 2, "任务3 成功 2 个，实际 \(r3.succeeded)")
check(exists("所有目录同名JPG的RAW/IMG_A.CR3"), "IMG_A.CR3 进入匹配目录")
check(exists("所有目录同名JPG的RAW/img_c.cr3"), "img_c.cr3 进入匹配目录")

// 任务2：汇总全部 RAW（复制）—— 2 个匹配 RAW 已进入生成目录，会被跳过，剩 IMG_B + IMG_D
let plan2 = mgr.preview(for: .allRaw)
check(plan2.count == 2, "任务2 复制全部 RAW 2 个（跳过生成目录），实际 \(plan2.count)")
let r2 = mgr.run(.allRaw)
check(r2.succeeded == 2, "任务2 复制成功 2 个，实际 \(r2.succeeded)")
check(exists("IMG_B.CR3"), "复制模式下原文件仍保留")
check(exists("全部RAW/IMG_B.CR3"), "复制产物进入全部RAW目录")

// ============ 范围开关测试（独立干净目录）============
let suuid = UUID().uuidString.prefix(8)
let rootS = URL(fileURLWithPath: NSTemporaryDirectory() + "BPMScopeTest-\(suuid)")
try fm.createDirectory(at: rootS, withIntermediateDirectories: true)
func touchS(_ rel: String) {
    let url = rootS.appendingPathComponent(rel)
    try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    fm.createFile(atPath: url.path, contents: Data("z".utf8))
}
func existsS(_ rel: String) -> Bool { fm.fileExists(atPath: rootS.appendingPathComponent(rel).path) }

// 根目录 1 个无匹配 RAW，子目录 1 个无匹配 RAW / 1 个落单 JPG
touchS("ROOT_RAW.CR3")
touchS("sub/SUB_RAW.CR3")
touchS("sub/SUB_SOLO.JPG")

let mgrS = PhotoManager()
mgrS.setRoot(rootS)

// 默认含子文件夹：3 个任务都应看到子目录里的文件
check(mgrS.preview(for: .unmatchedRaw).count == 2, "含子文件夹：无匹配 RAW 2 个（ROOT+SUB）")
check(mgrS.preview(for: .deleteOrphanJpg).count == 1, "含子文件夹：落单 JPG 1 个（SUB_SOLO）")
check(mgrS.stats.dirCount == 2 && mgrS.stats.rawCount == 2 && mgrS.stats.jpgCount == 1,
      "含子文件夹统计：2 目录 / 2 RAW / 1 JPG，实际 \(mgrS.stats.dirCount)/\(mgrS.stats.rawCount)/\(mgrS.stats.jpgCount)")

// 关闭范围：只看根目录（统计须随勾选框即时重算）
mgrS.includeSubfolders = false
check(mgrS.preview(for: .unmatchedRaw).count == 1, "仅当前文件夹：无匹配 RAW 1 个（仅 ROOT）")
check(mgrS.preview(for: .deleteOrphanJpg).count == 0, "仅当前文件夹：落单 JPG 0 个（子目录被排除）")
check(mgrS.targetURL(for: .matchedRaw)?.lastPathComponent == "当前目录同名JPG的RAW", "仅当前文件夹：目标目录名为当前目录版")
check(mgrS.stats.dirCount == 1 && mgrS.stats.rawCount == 1 && mgrS.stats.jpgCount == 0 && mgrS.stats.orphanJpgCount == 0,
      "关闭范围后统计重算：1 目录 / 1 RAW / 0 JPG，实际 \(mgrS.stats.dirCount)/\(mgrS.stats.rawCount)/\(mgrS.stats.jpgCount)")

mgrS.includeSubfolders = true
check(mgrS.targetURL(for: .matchedRaw)?.lastPathComponent == "所有目录同名JPG的RAW", "含子文件夹：目标目录名为所有目录版")
check(mgrS.stats.dirCount == 2 && mgrS.stats.rawCount == 2 && mgrS.stats.jpgCount == 1,
      "重新勾选后统计恢复：2 目录 / 2 RAW / 1 JPG，实际 \(mgrS.stats.dirCount)/\(mgrS.stats.rawCount)/\(mgrS.stats.jpgCount)")
try? fm.removeItem(at: rootS)

// ============ 删除任务测试（独立干净目录）============
let uuid = UUID().uuidString.prefix(8)
let root2 = URL(fileURLWithPath: NSTemporaryDirectory() + "BPMTrashTest-\(uuid)")
try fm.createDirectory(at: root2, withIntermediateDirectories: true)
func touch2(_ rel: String) {
    let url = root2.appendingPathComponent(rel)
    try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    fm.createFile(atPath: url.path, contents: Data("y".utf8))
}
func exists2(_ rel: String) -> Bool { fm.fileExists(atPath: root2.appendingPathComponent(rel).path) }

// 根目录：DEL_A 有 RAW+JPG（保留）；DEL_B 只有 RAW（应删）；DEL_SOLO 只有 JPG（应删）
touch2("DEL_A.CR3"); touch2("DEL_A.JPG")
touch2("DEL_B.CR3")
touch2("sub/DEL_SOLO.JPG")

let mgr2 = PhotoManager()
mgr2.setRoot(root2)
check(mgr2.stats.orphanJpgCount == 1, "无同名 RAW 的 JPG 1 个（DEL_SOLO），实际 \(mgr2.stats.orphanJpgCount)")

// 删除无同名 JPG 的 RAW
let pDelRaw = mgr2.preview(for: .deleteUnmatchedRaw)
check(pDelRaw.count == 1, "删除任务预览 1 个 RAW（DEL_B），实际 \(pDelRaw.count)")
let rDelRaw = mgr2.run(.deleteUnmatchedRaw)
check(rDelRaw.succeeded == 1 && rDelRaw.isTrash, "删除 RAW 成功 1 个且标记为废纸篓，实际 \(rDelRaw.succeeded)")
check(!exists2("DEL_B.CR3"), "DEL_B.CR3 已从原位置消失（进了废纸篓）")
check(exists2("DEL_A.CR3"), "有匹配的 DEL_A.CR3 未被删除")

// 撤销删除：从废纸篓搬回
let uDel = mgr2.undoLast()
check(uDel.trashedRestored == 1 && uDel.failed == 0, "撤销从废纸篓搬回 1 个，实际 \(uDel.trashedRestored)/\(uDel.failed)")
check(exists2("DEL_B.CR3"), "DEL_B.CR3 撤销后回到原位置")

// 删除无同名 RAW 的 JPG
let pDelJpg = mgr2.preview(for: .deleteOrphanJpg)
check(pDelJpg.count == 1, "删除任务预览 1 个 JPG（DEL_SOLO），实际 \(pDelJpg.count)")
let rDelJpg = mgr2.run(.deleteOrphanJpg)
check(rDelJpg.succeeded == 1, "删除 JPG 成功 1 个，实际 \(rDelJpg.succeeded)")
check(!exists2("sub/DEL_SOLO.JPG"), "DEL_SOLO.JPG 已从原位置消失")
let uDel2 = mgr2.undoLast()
check(uDel2.trashedRestored == 1 && exists2("sub/DEL_SOLO.JPG"), "撤销后 DEL_SOLO.JPG 回到 sub")

// 安全回归测试，仅使用独立临时文件。
let safeRoot = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try fm.createDirectory(at: safeRoot, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: safeRoot) }
func photo(_ path: String) -> URL { safeRoot.appendingPathComponent(path) }
func put(_ path: String, _ text: String = "photo") throws {
    try fm.createDirectory(at: photo(path).deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: photo(path), options: .atomic)
}
let safe = PhotoManager()
try put("A.CR3")
safe.setRoot(safeRoot)
try put("A.JPG")
check(safe.run(.deleteUnmatchedRaw).failed == 1 && safe.preview(for: .deleteUnmatchedRaw).isEmpty, "新增配对后阻止过期删除")
check(safe.run(.jpg).succeeded == 1, "汇总 JPG")
safe.setRoot(safeRoot)
check(safe.preview(for: .deleteUnmatchedRaw).isEmpty, "重新打开目录后保护已移走 JPG 的 RAW")
check(safe.undoLast().failed == 0 && safe.run(.matchedRaw).succeeded == 1, "撤销汇总后移出匹配 RAW")
check(safe.preview(for: .deleteOrphanJpg).isEmpty, "保护移出 RAW 后留下的 JPG")
try put("A.CR3", "new")
check(safe.undoLast().renamed == 1 && fm.fileExists(atPath: photo("A_1.CR3").path), "恢复重名文件到同级目录")
try put("sub/A.CR3")
safe.rescan()
check(safe.run(.allRaw).succeeded == 3 && fm.fileExists(atPath: photo("全部RAW/A_2.CR3").path), "多目录重名自动编号")
for record in safe.logs where record.type == "copy" {
    try put("全部RAW/" + URL(fileURLWithPath: record.dst).lastPathComponent, "replacement")
}
check(safe.undoLast().failed == 3 && safe.canUndo, "撤销保留已替换的副本和日志")
check(try String(contentsOf: photo("全部RAW/A.CR3"), encoding: .utf8) == "replacement", "替换内容仍在")
check(safe.run(.unmatchedRaw).succeeded == 2, "批量移出两份 RAW")
let moved = photo("sub/无同名JPG的RAW/A.CR3")
try fm.moveItem(at: moved, to: photo("manual"))
let partial = safe.undoLast()
check(partial.failed == 1 && safe.logs.filter { $0.type == "move" }.count == 1, "部分撤销仅保留失败的移动项")
try fm.moveItem(at: photo("manual"), to: moved)
check(safe.undoLast().failed == 0 && fm.fileExists(atPath: photo("sub/A.CR3").path), "缺失文件放回后可重试")
try put("sub/A.CR3", "changed")
check(safe.run(.deleteUnmatchedRaw).failed == 1 && fm.fileExists(atPath: photo("sub/A.CR3").path), "同路径替换后阻止删除")
let journal = photo("操作日志.jsonl")
try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: journal.path)
check(safe.run(.jpg).failed == 1 && fm.fileExists(atPath: photo("A.JPG").path), "只读日志阻止移动")
try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: journal.path)
try put("操作日志.jsonl", "{broken")
check(safe.run(.jpg).failed == 1 && fm.fileExists(atPath: photo("A.JPG").path), "日志损坏时停止整理")
check(try String(contentsOf: photo("操作日志.jsonl"), encoding: .utf8) == "{broken", "不覆盖损坏的日志")

check(mgr.undoLast().failed == 0 && exists("IMG_B.CR3") && !exists("全部RAW/IMG_B.CR3"), "撤销复制将未变更副本移入废纸篓并保留原件")
// 全部 JPG 清理包含配对照片，沿用扫描范围和撤销机制。
touch2("sub/DEL_A.JPG")
touch2("sub/extra.JpEg")
touch2("所有目录JPG/keep.jpg")
touch2(".hidden.jpg")
mgr2.rescan()
mgr2.includeSubfolders = false
check(mgr2.preview(for: .deleteAllJpg).map { $0.source.lastPathComponent } == ["DEL_A.JPG"], "仅当前目录包含配对 JPG")
mgr2.includeSubfolders = true
check(mgr2.preview(for: .deleteAllJpg).count == 4, "递归包含混合大小写 JPEG 和同名文件")
touch2("late.jpg")
check(mgr2.run(.deleteAllJpg).failed == 1 && exists2("DEL_A.JPG"), "新增 JPG 后要求重新确认")
let allJpgResult = mgr2.run(.deleteAllJpg)
check(allJpgResult.isTrash && allJpgResult.succeeded == 5 && allJpgResult.failed == 0, "所有选中 JPG 进入废纸篓")
check(exists2("DEL_A.CR3") && exists2("DEL_B.CR3") && exists2(".hidden.jpg") && exists2("所有目录JPG/keep.jpg"), "保留 RAW、隐藏文件和生成目录")
check(mgr2.preview(for: .deleteUnmatchedRaw).map { $0.source.lastPathComponent } == ["DEL_B.CR3"], "删除所有 JPG 后保护原本配对的 RAW")
check(mgr2.undoLast().trashedRestored == 5 && exists2("sub/DEL_A.JPG") && exists2("DEL_A.JPG") && exists2("sub/extra.JpEg"), "撤销恢复同名 JPG 和 JPEG 到各自目录")
// 仅删除 CR3 和同目录同主文件名的 XMP。
let preserved = ["DEL_A.NEF", "DEL_A.ARW", "DEL_A.DNG", "DEL_A.CR2", "DEL_A.JPG",
                 "DEL_B.CR3.xmp", "unrelated.xmp", "sub/DEL_A.xmp", "sub/solo.NEF", "sub/solo.XMP"]
for name in preserved { touch2(name) }
touch2("del_a.XmP")
touch2("sub/Trip.01.cR3")
touch2("sub/TRIP.01.xmp")
mgr2.rescan()
mgr2.includeSubfolders = false
check(Set(mgr2.preview(for: .deleteCr3).map { $0.source.lastPathComponent }) == ["DEL_A.CR3", "del_a.XmP", "DEL_B.CR3"], "仅当前目录含 CR3 和对应 XMP，无 XMP 也可清理")
check(mgr2.stats.rawCount == 6 && mgr2.preview(for: .allRaw).count == 6, "XMP 不计入 RAW 或参与汇总")
mgr2.includeSubfolders = true
check(mgr2.preview(for: .deleteCr3).count == 5, "递归匹配多点文件名、混合大小写，不跨目录")
touch2("DEL_B.xmp")
check(mgr2.run(.deleteCr3).failed == 1 && exists2("DEL_B.CR3"), "XMP 清单变化需重新确认")
let cr3Files = ["DEL_A.CR3", "del_a.XmP", "DEL_B.CR3", "DEL_B.xmp", "sub/Trip.01.cR3", "sub/TRIP.01.xmp"]
let cr3Result = mgr2.run(.deleteCr3)
check(cr3Result.isTrash && cr3Result.succeeded == 6 && cr3Files.allSatisfy { !exists2($0) }, "CR3 与同名 XMP 移入废纸篓")
check(preserved.allSatisfy(exists2), "保留同名其他 RAW、JPG、无关及跨目录 XMP")
check(mgr2.preview(for: .deleteCr3).isEmpty, "不重复清理其他格式")
check(mgr2.undoLast().trashedRestored == 6 && cr3Files.allSatisfy(exists2), "一次撤销恢复所有 CR3 及 XMP")
print("ALL DONE. root=\(root.path) root2=\(root2.path)")
try? fm.removeItem(at: root)
try? fm.removeItem(at: root2)
