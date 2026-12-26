import CWalk
import Foundation

/// Folders that some tool can make again from what the project keeps.
enum Junk: String, CaseIterable, Codable, Identifiable {
    case nodeModules, pods, androidBuild, cxx, gradle, iosBuild, next, expo, turbo, swiftBuild, rust, dart, browserClone, scratch, chromeProfile, derived, worktree, easBuild
    var id: String { rawValue }
    var label: String { switch self { case .nodeModules: "node_modules"; case .pods: "Pods"; case .androidBuild: "build (Android)"; case .cxx: ".cxx"; case .gradle: ".gradle"; case .iosBuild: "build (iOS)"; case .next: ".next"; case .expo: ".expo"; case .turbo: ".turbo"; case .swiftBuild: ".build (Swift)"; case .rust: "target (Rust)"; case .dart: L("Flutter i Dart"); case .browserClone: L("Clons de Chrome"); case .scratch: L("Carpetes de sessions"); case .chromeProfile: L("Perfils de Chrome de proves"); case .derived: L("Compilacions d'Xcode temporals"); case .worktree: L("Worktrees d'agents"); case .easBuild: L("Builds d'EAS") } }
    /// How it comes back, or why it is not missed.
    var remake: String { switch self { case .nodeModules: L("Es recupera amb npm install"); case .pods: L("Es recupera amb pod install"); case .next, .expo, .turbo: L("Es refà en arrencar"); case .browserClone: L("El navegador en fa un de nou en obrir-se"); case .scratch: L("Era feina temporal d'una sessió tancada"); case .chromeProfile: L("Es refà en obrir-lo"); case .worktree: L("Tot és a la seva branca de git"); case .easBuild: L("Era una còpia temporal del projecte"); default: L("Es refà en compilar") } }
    static let names: Set<String> = ["node_modules", "Pods", "build", ".cxx", ".gradle", ".next", ".expo", ".turbo", ".build", "target", ".dart_tool"]

    /// What this folder is, but only when the file that can regenerate it stands beside it. A name alone proves nothing.
    static func of(_ name: String, in parent: String) -> Junk? {
        func has(_ f: String...) -> Bool { f.contains { access(parent + "/" + $0, F_OK) == 0 } }
        switch name {
        case "node_modules": return has("package.json") ? .nodeModules : nil
        case "Pods": return has("Podfile") ? .pods : nil
        case ".next": return has("package.json") ? .next : nil
        case ".expo": return has("package.json") ? .expo : nil
        case ".turbo": return has("package.json") ? .turbo : nil
        case ".cxx": return has("build.gradle", "build.gradle.kts") ? .cxx : nil
        case ".gradle": return has("settings.gradle", "settings.gradle.kts") ? .gradle : nil
        case ".build": return has("Package.swift") ? .swiftBuild : nil
        case "target": return has("Cargo.toml") ? .rust : nil
        case ".dart_tool": return has("pubspec.yaml") ? .dart : nil
        case "build": return has("build.gradle", "build.gradle.kts") ? .androidBuild : has("pubspec.yaml") ? .dart : has("Podfile") ? .iosBuild : nil
        default: return nil
        }
    }
    var keepsProducts: Bool { [.androidBuild, .iosBuild, .dart, .rust, .swiftBuild].contains(self) }
}

/// May it go? `ready`: also by itself. `ask`: only when the person presses. `no`: never.
enum Gate: Equatable { case ready, ask(String), no(String)
    var why: String? { switch self { case .ready: nil; case .ask(let s), .no(let s): s } }
    var allowed: Bool { if case .no = self { false } else { true } }
}
struct Item: Identifiable, Equatable { let path: String, kind: Junk; var bytes: Int64; var apparent: Int64 = 0; var gate: Gate; var title: String? = nil; var id: String { path } }
struct Project: Identifiable, Equatable {
    let path: String; var items: [Item], touched: Date, busy: String?
    var id: String { path }; var isClones: Bool { path.hasSuffix(Clones.suffix) }; var isSpecial: Bool { isClones || path == Scratch.folder || path == Eas.folder }; var name: String { isClones ? Clones.title(path) : Self.special(path) ?? (path as NSString).lastPathComponent }; var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
    /// The name of a folder that is not a project, from its path or from the path of anything in it.
    static func special(_ p: String) -> String? {
        if p.hasPrefix(Clones.root + "/"), let r = p.range(of: Clones.suffix) { return Clones.title(String(p[..<r.upperBound])) }
        return Agents.inside(p, Scratch.folder) ? L("Sessions de Claude") : Agents.inside(p, Eas.folder) ? L("Builds d'EAS") : nil
    }
    var idleDays: Int { max(0, Int(Date().timeIntervalSince(touched) / 86_400)) }
}

enum Shell {
    /// Runs a tool and returns (status, output). Nothing configured inside an unknown repository is allowed to run.
    static func git(_ dir: String, _ a: String...) -> (Int32, String) {
        let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/git"); p.arguments = ["-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-C", dir] + a
        p.environment = ["GIT_OPTIONAL_LOCKS": "0", "LC_ALL": "C", "HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin"]; p.standardOutput = o; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return (-1, "") }
        let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return (p.terminationStatus, String(decoding: d.prefix(4_194_304), as: UTF8.self))
    }
}

/// The path without links. (Foundation's own version hides /private, which would never match what the system reports.)
func real(_ p: String) -> String { realpath(p, nil).map { defer { free($0) }; return String(cString: $0) } ?? p }

/// Chrome and its relatives clone their whole app into a temporary folder each time they open, and leave it there if they are killed.
enum Clones {
    static let suffix = ".code_sign_clone"
    static var root: String = { var b = [CChar](repeating: 0, count: 1024); confstr(_CS_DARWIN_USER_TEMP_DIR, &b, 1024); return (real(String(cString: b)) as NSString).deletingLastPathComponent + "/X" }()
    static func folders() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []).filter { $0.hasSuffix(suffix) }.map { root + "/" + $0 }.filter(Finder.isRealFolder) }
    static func bundle(_ folder: String) -> String { String((folder as NSString).lastPathComponent.dropLast(suffix.count)) }
    static func title(_ folder: String) -> String { let b = bundle(folder), n = ["com.google.Chrome": "Chrome", "com.brave.Browser": "Brave", "com.microsoft.edgemac": "Edge"][b] ?? b.split(separator: ".").last.map(String.init) ?? b; return L("Clons de \(n)") }
    static func app(_ p: Proc) -> String? { guard let r = p.path.range(of: ".app/") else { return nil }; return Bundle(path: String(p.path[..<r.lowerBound]) + ".app")?.bundleIdentifier }
    /// A clone may belong to any browser that was already open, or opening, when it was made.
    static func gate(_ path: String, in ps: [Proc]) -> Gate {
        let folder = (path as NSString).deletingLastPathComponent; var s = stat()
        guard (path as NSString).lastPathComponent.hasPrefix("code_sign_clone."), folder.hasSuffix(suffix), (folder as NSString).deletingLastPathComponent == root, Finder.isRealFolder(path), lstat(path, &s) == 0 else { return .no(L("Ha canviat")) }
        let born = Double(s.st_birthtimespec.tv_sec), b = bundle(folder)
        if Date().timeIntervalSince1970 - born < 600 { return .no(L("Acabat de crear")) }
        for p in ps where app(p) == b || p.path.hasPrefix(path + "/") { if p.path.hasPrefix(path + "/") || born > Double(p.id.start) / 1e6 - 120 { return .no(L("Potser el fa servir el navegador obert")) } }
        return .ready
    }
    static func project(_ folder: String, _ ps: [Proc]) -> Project {
        let i = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasPrefix("code_sign_clone.") }.map { n -> Item in let p = folder + "/" + n, s = cw_measure(p); return Item(path: p, kind: .browserClone, bytes: Int64(s.bytes), apparent: Int64(s.apparent), gate: gate(p, in: ps)) }
        return Project(path: folder, items: i.sorted { $0.apparent > $1.apparent }, touched: .distantPast, busy: nil)
    }
}

enum Finder {
    static let holding = ".cosmorama-paperera"
    static func isRealFolder(_ p: String) -> Bool { var s = stat(); return lstat(p, &s) == 0 && s.st_mode & S_IFMT == S_IFDIR }
    /// Workspaces must be ordinary folders somewhere inside the home folder or another disk; never the home folder itself, the system or the library.
    static func refuse(root p: String) -> String? {
        let r = real(p), home = NSHomeDirectory()
        if !isRealFolder(r) { return L("Aquesta carpeta no existeix.") }
        if r == "/" || r == "/Users" || r == home || home.hasPrefix(r + "/") { return L("És massa general. Tria la carpeta on tens els projectes.") }
        for bad in [home + "/Library", home + "/.Trash", "/System", "/Library", "/Applications", "/usr", "/bin", "/opt", "/private/etc"] where r == bad || r.hasPrefix(bad + "/") { return L("Aquesta carpeta és del sistema.") }
        if r.hasPrefix("/Volumes/"), r.split(separator: "/").count < 3 { return L("Tria una carpeta de dins del disc.") }
        return nil
    }
    static func projects(in root: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []).filter { !$0.hasPrefix(".") }.map { root + "/" + $0 }.filter(isRealFolder).sorted() }

    /// Walks the project's own files: finds the folders that can be made again and the last time somebody worked there.
    static func look(_ project: String) -> (found: [(String, Junk)], touched: Date) {
        var found: [(String, Junk)] = [], newest = 0
        func stamp(_ p: String) { var s = stat(); if lstat(p, &s) == 0 { newest = max(newest, s.st_mtimespec.tv_sec) } }
        func walk(_ dir: String, _ depth: Int) {
            guard depth < 9, let d = opendir(dir) else { return }; var subs: [String] = []
            while let e = readdir(d) {
                let n = withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: 1024) { String(cString: $0) } }; if n == "." || n == ".." || n == ".DS_Store" { continue }
                let p = dir + "/" + n
                if e.pointee.d_type == DT_DIR {
                    if n == ".git" { for f in ["HEAD", "logs/HEAD", "FETCH_HEAD"] { stamp(p + "/" + f) }; continue }
                    if Junk.names.contains(n) { if let k = Junk.of(n, in: dir) { found.append((p, k)); continue }; if n == "node_modules" || n == "Pods" { continue } }
                    subs.append(p)
                } else if e.pointee.d_type == DT_REG { stamp(p) }
            }
            closedir(d); for s in subs { walk(s, depth + 1) }
        }
        walk(project, 0); return (found, Date(timeIntervalSince1970: TimeInterval(newest)))
    }

    /// Decides about one folder, from scratch every time.
    static func gate(_ path: String, _ kind: Junk, project: String, product: Bool) -> Gate {
        let parent = (path as NSString).deletingLastPathComponent, name = (path as NSString).lastPathComponent
        guard isRealFolder(path), Junk.of(name, in: parent) == kind else { return .no(L("Ha canviat")) }
        let inRepo = Shell.git(parent, "rev-parse", "--is-inside-work-tree")
        if inRepo.0 == 0 {
            let t = Shell.git(parent, "ls-files", "--", ":(literal)" + name); if t.0 != 0 { return .no(L("No s'ha pogut comprovar a git")) }; if !t.1.isEmpty { return .no(L("Té fitxers desats a git")) }
        } else if inRepo.0 != 128 { return .no(L("No s'ha pogut comprovar a git")) }
        if inRepo.0 == 128, hasRepo(parent, upTo: project) { return .no(L("No s'ha pogut comprovar a git")) }
        if inRepo.0 == 0, Shell.git(parent, "check-ignore", "-q", "--", name).0 != 0 { return .ask(L("No és al .gitignore")) }
        if kind.keepsProducts && product { return .ask(L("Hi ha un instal·lador acabat")) }
        if kind == .nodeModules && !lock(parent, upTo: project, ["package-lock.json", "yarn.lock", "pnpm-lock.yaml", "bun.lock", "bun.lockb", "npm-shrinkwrap.json"]) { return .ask(L("Sense lockfile: les versions podrien canviar")) }
        if kind == .pods && !lock(parent, upTo: parent, ["Podfile.lock"]) { return .ask(L("Sense Podfile.lock: les versions podrien canviar")) }
        return .ready
    }
    private static func up(_ from: String, _ to: String, _ f: (String) -> Bool) -> Bool { var d = from; while true { if f(d) { return true }; if d == to || d.count <= to.count { return false }; d = (d as NSString).deletingLastPathComponent } }
    private static func lock(_ from: String, upTo: String, _ n: [String]) -> Bool { up(from, upTo) { d in n.contains { access(d + "/" + $0, F_OK) == 0 } } }
    private static func hasRepo(_ from: String, upTo: String) -> Bool { up(from, upTo) { access($0 + "/.git", F_OK) == 0 } }
}

/// Measuring takes work, so sizes of projects where nothing moved are kept for a day. They are only figures to show: what may be deleted is always decided afresh.
final class Sizes: @unchecked Sendable {
    private struct Known: Codable { let bytes: Int64, apparent: Int64, product: Bool, mark: String, at: Date }
    private var all: [String: Known] = [:], file: URL; private let lock = NSLock(); private(set) var measured = 0
    init(_ f: URL) { file = f; all = (try? JSONDecoder().decode([String: Known].self, from: Data(contentsOf: f))) ?? [:] }
    private func mark(_ p: String, _ touched: Date) -> String { ([p, p + "/.package-lock.json", p + "/Manifest.lock"].map { f in var s = stat(); return lstat(f, &s) == 0 ? "\(s.st_mtimespec.tv_sec).\(s.st_mtimespec.tv_nsec)" : "-" } + ["\(Int(touched.timeIntervalSince1970))"]).joined(separator: "|") }
    /// `light`: what is in use is not measured now, the last figure will do.
    func size(_ p: String, touched: Date, busy: Bool, light: Bool = false) -> CWSize {
        let m = mark(p, touched); lock.lock(); let k = all[p]; lock.unlock()
        let age = k.map { Date().timeIntervalSince($0.at) } ?? .infinity
        // A project in use changes all the time and cannot be cleaned anyway: a figure from this morning will do
        if light && busy { return k.map { CWSize(bytes: UInt64($0.bytes), apparent: UInt64($0.apparent), files: 0, product: $0.product) } ?? CWSize() }
        if let k, busy ? age < 6 * 3600 : k.mark == m && age < 86_400 { return CWSize(bytes: UInt64(k.bytes), apparent: UInt64(k.apparent), files: 0, product: k.product) }
        let s = cw_measure(p); lock.lock(); measured += 1; all[p] = Known(bytes: Int64(s.bytes), apparent: Int64(s.apparent), product: s.product, mark: m, at: Date()); lock.unlock(); return s
    }
    func save() { lock.lock(); all = all.filter { Date().timeIntervalSince($0.value.at) < 86_400 }; let d = try? JSONEncoder().encode(all); lock.unlock(); try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true); try? d?.write(to: file, options: .atomic) }
}
struct Record: Codable, Identifiable, Equatable { var id = UUID(); let date: Date, project: String, kind: Junk, bytes: Int64, auto: Bool }
struct Held: Equatable { let slot: String, original: String, item: Item, project: String; var trees: [Tree] = [] }
/// Who asks: the person, the slow automatic cleaning (days without work) or the autopilot (seconds of quiet).
enum Who { case hand, days(Int), pilot(Double); var byHand: Bool { if case .hand = self { true } else { false } } }
struct Refusal: Error { let why: String; init(_ w: String) { why = w } }

/// Removing happens in two steps: a rename into a holding folder on the same disk (instant, and it can be undone), and later the real deletion.
enum Cleaner {
    static func take(_ i: Item, project: String, root: String, who: Who, owners: Owners, roots: [String], quiet: Double) throws -> Held {
        if Model.readOnly { throw Refusal(L("Mode de mesura: no es toca res")) }
        guard real(i.path) == i.path, i.path.hasPrefix(project + "/"), project.hasPrefix(root + "/") else { throw Refusal(L("La ruta no és la que s'esperava")) }
        // Everything is checked again here: minutes may have passed since the scan
        let ps = Procs.fresh(), byHand = who.byHand, special = Project(path: project, items: [], touched: .distantPast, busy: nil).isSpecial, own = special || i.kind == .worktree; var trees: [Tree] = []
        if let b = Procs.user(of: own ? i.path : project, in: ps) { throw Refusal(b) }; let g: Gate
        switch i.kind {
        case .browserClone: g = Clones.gate(i.path, in: ps)
        case .worktree: g = Trees.gate(i.path, project: project, quiet: quiet, .read(ps, owners, roots)); if let r = Git.repo(i.path) { trees = [Tree(repo: r, path: i.path)] }
        case .easBuild: g = Eas.gate(i.path, quiet: quiet, .read(ps, owners, roots))
        case _ where project == Scratch.folder: let l = Scratch.look(Scratch.session(of: i.path)); g = Scratch.gate(i.path, i.kind, quiet: quiet, .read(ps, owners, roots), seen: l); if i.kind == .scratch { trees = l.gits.compactMap { d in Git.pending(d) == nil ? Git.repo(d).map { Tree(repo: $0, path: d) } : nil } }
        default: g = Finder.gate(i.path, i.kind, project: project, product: i.kind.keepsProducts ? cw_measure(i.path).product : false)
        }
        switch g { case .no(let w): throw Refusal(w); case .ask(let w) where !byHand: throw Refusal(w); default: break }
        if !own { switch who { case .hand: break
            case .days(let d): if Date().timeIntervalSince(Finder.look(project).touched) < Double(d) * 86_400 { throw Refusal(L("S'hi acaba de treballar")) }
            case .pilot(let q): if let w = Pilot.free(project, touched: Finder.look(project).touched, quiet: q, .read(ps, owners, roots)) { throw Refusal(w) } } }
        let hold = root + "/" + Finder.holding; mkdir(hold, 0o700); guard Finder.isRealFolder(hold) else { throw Refusal(L("No s'ha pogut preparar la paperera")) }
        let slot = hold + "/" + UUID().uuidString; guard mkdir(slot, 0o700) == 0 else { throw Refusal(L("No s'ha pogut preparar la paperera")) }
        try? i.path.write(toFile: slot + "/origen.txt", atomically: true, encoding: .utf8)
        guard rename(i.path, slot + "/contingut") == 0 else { let e = String(cString: strerror(errno)); try? FileManager.default.removeItem(atPath: slot); throw Refusal(e) }
        return Held(slot: slot, original: i.path, item: i, project: project, trees: trees)
    }
    /// Back where it was, unless something new is already there.
    static func putBack(_ h: Held) -> Bool { guard renamex_np(h.slot + "/contingut", h.original, UInt32(RENAME_EXCL)) == 0 else { return false }; try? FileManager.default.removeItem(atPath: h.slot); rmdir((h.slot as NSString).deletingLastPathComponent); return true }
    static func purge(_ h: Held) -> Bool { let ok = purge(slot: h.slot); if ok { h.trees.forEach(Git.forget) }; return ok }
    private static func purge(slot: String) -> Bool {
        if Model.readOnly { return false }
        let hold = (slot as NSString).deletingLastPathComponent
        guard (hold as NSString).lastPathComponent == Finder.holding, UUID(uuidString: (slot as NSString).lastPathComponent) != nil, Finder.isRealFolder(hold), Finder.isRealFolder(slot), access(slot + "/origen.txt", F_OK) == 0 else { return false }
        let ok = (try? FileManager.default.removeItem(atPath: slot)) != nil; rmdir(hold); return ok
    }
    /// Finishes what a previous run had already taken away.
    static func purgeLeftovers(root: String) { let h = root + "/" + Finder.holding; for s in (try? FileManager.default.contentsOfDirectory(atPath: h)) ?? [] { _ = purge(slot: h + "/" + s) }; rmdir(h) }
}
