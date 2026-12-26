import CWalk
import Foundation

/// A coding agent that is open right now.
struct Agent: Identifiable, Equatable { let pid: Int32, session: String, cwd: String, name: String, busy: Bool, codex: Bool; var asks = false; var id: Int32 { pid } }

enum Agents {
    static var home = NSHomeDirectory()
    private struct Card: Decodable { let pid: Int32, sessionId: String, cwd: String, startedAt: Double, name: String?, status: String?, waitingFor: String? }
    static func isClaude(_ p: Proc) -> Bool { p.name == "claude" || p.path.contains("/claude/versions/") }

    private static func cards() -> [Card] {
        let dir = home + "/.claude/sessions"
        return ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".json") }.compactMap { f in
            guard let d = FileManager.default.contents(atPath: dir + "/" + f), let c = try? JSONDecoder().decode(Card.self, from: d) else { return nil }
            guard let s = Procs.start(of: c.pid), Double(s) / 1000 < c.startedAt + 60_000 else { return nil }; return c }       // closed, or its pid now belongs to somebody else
    }
    /// What each open Claude Code session is doing. Codex does not say.
    static func moods() -> [String: Bells.Mood] { Dictionary(cards().map { ($0.sessionId, Bells.Mood($0.status, $0.waitingFor)) }, uniquingKeysWith: { a, _ in a }) }
    /// Claude Code keeps a card for each open session. A process without a card still counts, by the folder it stands in.
    static func live(_ ps: [Proc]) -> [Agent] {
        var out = cards().map { c in Agent(pid: c.pid, session: c.sessionId, cwd: c.cwd, name: c.name ?? "Claude", busy: c.status == "busy", codex: false, asks: Bells.Mood(c.status, c.waitingFor) == .asks) }
        for p in ps where !out.contains(where: { $0.pid == p.id.pid }) {
            guard let w = p.cwd, w != "/", w != home else { continue }; let codex = p.name == "codex" && !p.args.contains("app-server")
            if codex || isClaude(p) { out.append(Agent(pid: p.id.pid, session: "", cwd: w, name: codex ? "Codex" : "Claude", busy: true, codex: codex)) }
        }
        return out.sorted { ($0.busy ? 0 : 1, $0.pid) < ($1.busy ? 0 : 1, $1.pid) }
    }
    static func inside(_ p: String, _ folder: String) -> Bool { p == folder || p.hasPrefix(folder + "/") }
    /// The project (a folder right under a workspace) a path belongs to
    static func project(_ cwd: String, _ roots: [String]) -> String? {
        for c in [real(cwd), cwd] { for r in roots where c.hasPrefix(r + "/") { return r + "/" + c.dropFirst(r.count + 1).prefix { $0 != "/" } } }; return nil
    }
    static func at(_ project: String, _ a: [Agent]) -> Agent? { a.first { inside($0.cwd, project) || inside(real($0.cwd), project) } }
}

/// Which session made which temporary folder. It is written near the top of every session's log.
final class Owners: @unchecked Sendable {
    struct Owner: Equatable { let session: String, cwd: String, log: String; var last: Date }
    private struct Seen { var size: Int, folder: String?, cwd: String? }
    private var seen: [String: Seen] = [:]; private let lock = NSLock()
    func all() -> [String: [Owner]] {
        lock.lock(); defer { lock.unlock() }; let base = Agents.home + "/.claude/projects", fm = FileManager.default; var out: [String: [Owner]] = [:], alive: Set<String> = []
        for d in (try? fm.contentsOfDirectory(atPath: base)) ?? [] { for f in (try? fm.contentsOfDirectory(atPath: base + "/" + d)) ?? [] where f.hasSuffix(".jsonl") {
            let p = base + "/" + d + "/" + f; var s = stat(); guard lstat(p, &s) == 0 else { continue }; alive.insert(p); let size = Int(s.st_size)
            var k = seen[p] ?? Seen(size: -1, folder: nil, cwd: nil)
            if k.size != size, k.folder == nil || k.cwd == nil, k.size < Self.head { (k.folder, k.cwd) = autoreleasepool { Self.read(p) }; k.size = size; seen[p] = k }
            guard let c = k.cwd else { continue }
            out[k.folder ?? "", default: []].append(Owner(session: String(f.dropLast(6)), cwd: c, log: p, last: Date(timeIntervalSince1970: Double(s.st_mtimespec.tv_sec))))
        } }
        seen = seen.filter { alive.contains($0.key) }; return out
    }
    private static let head = 3_000_000
    private static func read(_ p: String) -> (String?, String?) {
        guard let h = FileHandle(forReadingAtPath: p) else { return (nil, nil) }; defer { try? h.close() }; let d = (try? h.read(upToCount: head)) ?? Data()
        func after(_ key: String, _ stop: Set<UInt8>) -> String? { guard let r = d.range(of: Data(key.utf8)) else { return nil }; return String(decoding: d[r.upperBound...].prefix(1024).prefix { !stop.contains($0) }, as: UTF8.self) }
        let end: Set<UInt8> = [0x22, 0x5C, 0x20, 0x60, 0x0A]; var f = after("cratchpad directory: ", end); if let x = f { f = x.hasSuffix("/scratchpad") ? String(x.dropLast(11)) : nil }
        return (f, after("\"cwd\":\"", [0x22, 0x5C]))
    }
}

/// Everything the decisions below need to know, read at one moment.
struct Now { let ps: [Proc], agents: [Agent], owners: [String: [Owners.Owner]], roots: [String]
    static func read(_ ps: [Proc], _ o: Owners, _ roots: [String]) -> Now { Now(ps: ps, agents: Agents.live(ps), owners: o.all(), roots: roots) }
    /// Commands are searched for the path too: a script may name a folder without standing in it.
    func using(_ path: String) -> String? { if let u = Procs.user(of: path, in: ps) { return u }; return ps.first { p in p.id.pid != getpid() && p.args.contains { $0.contains(path) } }.map { L("En ús: \($0.name)") } }
    /// Last sign of life of any session in a project
    func last(_ project: String) -> Date { owners.values.joined().filter { Agents.inside(real($0.cwd), project) || Agents.inside($0.cwd, project) }.map(\.last).max() ?? .distantPast }
    /// Projects where some agent has worked these last days
    func visited(days: Double = 14) -> Set<String> { Set(owners.values.joined().filter { Date().timeIntervalSince($0.last) < days * 86_400 }.compactMap { Agents.project($0.cwd, roots) } + agents.compactMap { Agents.project($0.cwd, roots) }) }
}
private func ago(_ d: Date) -> Double { Date().timeIntervalSince(d) }

enum Git {
    /// Why a working copy cannot be thrown away without losing something. Nil: every commit is in some branch and nothing is unsaved.
    static func pending(_ dir: String) -> String? {
        var s = stat(); guard lstat(dir + "/.git", &s) == 0 else { return L("No s'ha pogut comprovar a git") }; if s.st_mode & S_IFMT == S_IFDIR { return L("És un repositori sencer") }
        let g = Shell.git(dir, "rev-parse", "--absolute-git-dir"), top = Shell.git(dir, "rev-parse", "--show-toplevel"); guard g.0 == 0, top.0 == 0, real(line(top.1)) == real(dir), let main = repo(dir) else { return L("No s'ha pogut comprovar a git") }; let gd = line(g.1)
        for f in ["MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "BISECT_LOG", "rebase-merge", "rebase-apply"] where access(gd + "/" + f, F_OK) == 0 { return L("Hi ha una fusió a mitges") }
        if let l = try? String(contentsOfFile: gd + "/locked", encoding: .utf8) { let pid = l.range(of: "pid ").flatMap { Int32(l[$0.upperBound...].prefix { $0.isNumber }) }; if pid == nil || Procs.start(of: pid!) != nil { return L("Un agent el té reservat") } }
        let st = Shell.git(dir, "status", "--porcelain", "-z", "--ignored", "--untracked-files=normal"); guard st.0 == 0 else { return L("No s'ha pogut comprovar a git") }
        for e in st.1.split(separator: "\0") {
            guard e.hasPrefix("!! ") else { return L("Hi ha canvis sense desar a git") }; var f = String(e.dropFirst(3)); if f.hasSuffix("/") { f.removeLast() }; let n = (f as NSString).lastPathComponent
            if Junk.names.contains(n) || [".DS_Store", "expo-env.d.ts", "next-env.d.ts", "dist", "coverage"].contains(n) || n.hasSuffix(".tsbuildinfo") || n.hasSuffix(".log") { continue }
            if !Finder.isRealFolder(dir + "/" + f), FileManager.default.contentsEqual(atPath: dir + "/" + f, andPath: main + "/" + f) { continue }      // a copy of the main folder's own
            return L("Hi ha fitxers que no són a git: \(n)")
        }
        let r = Shell.git(dir, "for-each-ref", "--contains", "HEAD", "--count=1", "refs/heads", "refs/remotes", "refs/tags"); return r.0 == 0 && !r.1.isEmpty ? nil : L("Hi ha commits que no són a cap branca")
    }
    static func repo(_ dir: String) -> String? { let c = Shell.git(dir, "rev-parse", "--path-format=absolute", "--git-common-dir"); let p = line(c.1); return c.0 == 0 && p.hasSuffix("/.git") ? String(p.dropLast(5)) : nil }
    private static func line(_ s: String) -> String { s.trimmingCharacters(in: .newlines) }
    /// Once the folder is really gone, the repository can forget it. Branches stay.
    static func forget(_ t: Tree) { if access(t.path, F_OK) != 0 { _ = Shell.git(t.repo, "worktree", "remove", "--force", "--force", t.path) } }
}
struct Tree: Equatable { let repo: String, path: String }

/// Working copies that agents make for themselves inside a project.
enum Trees {
    static let mark = "/.claude/worktrees/"
    static func folders(_ project: String) -> [String] {
        let fm = FileManager.default; return ([project] + ((try? fm.contentsOfDirectory(atPath: project)) ?? []).filter { !$0.hasPrefix(".") && $0 != "node_modules" }.map { project + "/" + $0 }.filter(Finder.isRealFolder)).flatMap { d in ((try? fm.contentsOfDirectory(atPath: d + "/.claude/worktrees")) ?? []).map { d + mark + $0 } }.filter { Finder.isRealFolder($0) && access($0 + "/.git", F_OK) == 0 }
    }
    static func gate(_ path: String, project: String, quiet: Double, _ now: Now) -> Gate {
        guard path.contains(mark), Finder.isRealFolder(path) else { return .no(L("Ha canviat")) }
        if Agents.at(project, now.agents) != nil { return .no(L("Hi ha un agent al projecte")) }; if let u = now.using(path) { return .no(u) }
        if let w = Git.pending(path) { return .no(w) }
        return ago(Finder.look(path).touched) < quiet ? .ask(L("S'hi ha treballat fa poc")) : .ready
    }
}

/// The temporary folder that Claude Code gives to each session.
enum Scratch {
    static var folder = "/private/tmp/claude-\(getuid())/s"; static var root: String { (folder as NSString).deletingLastPathComponent }
    /// After this long the whole folder may go; before, only what can be made again.
    static let whole = 3 * 86_400.0
    private static func mine(_ p: String) -> Bool { var s = stat(); return lstat(p, &s) == 0 && s.st_mode & S_IFMT == S_IFDIR && s.st_uid == getuid() }
    static func sessions() -> [String] { guard mine(folder), real(folder) == folder else { return [] }; return ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { !$0.hasPrefix(".") && $0.allSatisfy { $0.isNumber || $0.isLetter || $0 == "-" } }.map { folder + "/" + $0 }.filter(mine) }

    /// Walks one session's folder: what can be made again, the repositories in it and the last change.
    static func look(_ top: String) -> (parts: [(String, Junk)], gits: [String], touched: Date) {
        var parts: [(String, Junk)] = [], gits: [String] = [], newest = 0; let fm = FileManager.default
        func stamp(_ p: String) { var s = stat(); if lstat(p, &s) == 0 { newest = max(newest, s.st_mtimespec.tv_sec) } }
        func walk(_ d: String, _ depth: Int) {
            guard depth < 9, let names = try? fm.contentsOfDirectory(atPath: d) else { return }; stamp(d); let set = Set(names)
            if depth > 1, set.contains("Local State"), set.contains("Default") { parts.append((d, .chromeProfile)); return }
            if depth > 1, set.contains("info.plist"), set.contains("Build"), set.contains("Logs") || set.contains("Index.noindex") { parts.append((d, .derived)); return }
            if set.contains(".git") { gits.append(d) }
            for n in names where n != ".git" { let p = d + "/" + n; var s = stat(); guard lstat(p, &s) == 0 else { continue }
                if s.st_mode & S_IFMT == S_IFDIR { if Junk.names.contains(n), let k = Junk.of(n, in: d) { parts.append((p, k)) } else { walk(p, depth + 1) } } else { newest = max(newest, s.st_mtimespec.tv_sec) } }
        }
        walk(top, 0); return (parts, gits, Date(timeIntervalSince1970: Double(newest)))
    }
    static func session(of p: String) -> String { folder + "/" + p.dropFirst(folder.count + 1).prefix { $0 != "/" } }
    static func owners(_ top: String, _ now: Now) -> [Owners.Owner] { now.owners[top] ?? [] }
    /// The part of the answer that is the same for the whole folder and for anything in it.
    private static func closed(_ top: String, quiet: Double, _ now: Now, touched: Date) -> Gate {
        guard mine(top), top.hasPrefix(folder + "/") else { return .no(L("Ha canviat")) }; if let u = now.using(top) { return .no(u) }; let o = owners(top, now)
        if o.contains(where: { x in now.agents.contains { a in !a.codex && (a.session == x.session || a.session.isEmpty && real(a.cwd) == real(x.cwd)) } }) { return .no(L("La sessió continua oberta")) }
        if o.contains(where: { x in !now.roots.contains { Agents.inside(x.cwd, $0) || Agents.inside(real(x.cwd), $0) } }) { return .no(L("És d'una feina de fora de les teves carpetes")) }
        let last = max(touched, o.map(\.last).max() ?? .distantPast)
        if o.isEmpty { return ago(last) < 86_400 ? .no(L("No se sap de quina sessió és")) : .ask(L("No se sap de quina sessió és")) }
        return ago(last) < quiet ? .ask(L("La sessió s'acaba de tancar")) : .ready
    }
    static func gate(_ path: String, _ kind: Junk, quiet: Double, _ now: Now, seen: (parts: [(String, Junk)], gits: [String], touched: Date)? = nil) -> Gate {
        let top = session(of: path), l = seen ?? look(top), g = closed(top, quiet: quiet, now, touched: l.touched); if case .no = g { return g }
        if kind == .scratch {
            guard path == top else { return .no(L("Ha canviat")) }
            for d in l.gits { if let w = Git.pending(d) { return .ask(w) } }; if g != .ready { return g }
            let last = max(l.touched, owners(top, now).map(\.last).max() ?? .distantPast); return ago(last) < whole ? .ask(L("Sencera, marxa sola al cap de 3 dies")) : .ready
        }
        guard l.parts.contains(where: { $0.0 == path && $0.1 == kind }) else { return .no(L("Ha canviat")) }; if kind == .chromeProfile || kind == .derived { return g }
        switch Finder.gate(path, kind, project: top, product: kind.keepsProducts && cw_measure(path).product) { case .no(let w): return .no(w); case .ask(let w) where kind.keepsProducts: return .ask(w); default: return g }
    }
    /// What was found in closed sessions. Nobody works there any more, so it holds for ten minutes, or until one of the waits ends. Taking anything always looks again.
    final class Memo: @unchecked Sendable { fileprivate var all: [String: (until: Date, items: [Item])] = [:]; func clear() { all = [:] } }
    static func project(_ now: Now, _ sizes: Sizes, quiet: Double, memo: Memo, light: Bool = false) -> Project? {
        var items: [Item] = [], kept: [String: (until: Date, items: [Item])] = [:]; let f = DateFormatter(); f.locale = tongue; f.setLocalizedDateFormatFromTemplate("dMMM")
        for top in sessions() {
            let o = owners(top, now), ended = o.map(\.last).max() ?? .distantPast, pre = closed(top, quiet: quiet, now, touched: .distantPast)
            let place = o.first.map { Agents.project($0.cwd, now.roots).map { ($0 as NSString).lastPathComponent } ?? ($0.cwd as NSString).lastPathComponent } ?? L("Sessió desconeguda")
            func one(_ s: CWSize, _ own: Int64, _ g: Gate, _ d: Date) -> Item { Item(path: top, kind: .scratch, bytes: max(0, own), apparent: Int64(s.apparent), gate: g, title: place + ", " + f.string(from: d)) }
            if !pre.allowed { let s = sizes.size(top, touched: ended, busy: true, light: light); if s.bytes >= 1_000_000 { items.append(one(s, Int64(s.bytes), pre, ended)) }; continue }
            if light, let k = memo.all[top], k.until > Date() { kept[top] = k; items += k.items; continue }
            let l = autoreleasepool { look(top) }, g = gate(top, .scratch, quiet: quiet, now, seen: l), s = sizes.size(top, touched: l.touched, busy: !g.allowed), last = max(l.touched, ended); var left = Int64(s.bytes), mine: [Item] = []
            if s.bytes >= 1_000_000 {
                if g.allowed && g != .ready { for (p, k) in l.parts { let z = sizes.size(p, touched: l.touched, busy: false); if z.bytes < 1_000_000 { continue }; left -= Int64(z.bytes); mine.append(Item(path: p, kind: k, bytes: Int64(z.bytes), apparent: Int64(z.apparent), gate: gate(p, k, quiet: quiet, now, seen: l), title: place + ": " + (p as NSString).lastPathComponent)) } }
                mine.append(one(s, left, g, last))
            }
            let next = [quiet, whole, 86_400].map { last.addingTimeInterval($0) }.filter { $0 > Date() } + [Date().addingTimeInterval(600)]; kept[top] = (next.min()!, mine); items += mine
        }
        memo.all = kept; return items.isEmpty ? nil : Project(path: folder, items: items.sorted { $0.bytes > $1.bytes }, touched: .distantPast, busy: nil)
    }
}

/// Local EAS builds copy the project to a temporary folder, and leave it there when they fail.
enum Eas {
    static var root: String = { var b = [CChar](repeating: 0, count: 1024); confstr(_CS_DARWIN_USER_TEMP_DIR, &b, 1024); return real(String(cString: b)) }(); static var folder: String { root + "/eas-build-local-nodejs" }
    private static func name(_ dir: String) -> String? { FileManager.default.contents(atPath: dir + "/package.json").flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["name"] as? String }
    /// The project it was copied from, by the name in its package.json
    static func source(_ path: String, _ roots: [String]) -> String? {
        guard let n = name(path + "/build") else { return nil }; let fm = FileManager.default
        for r in roots { for p in Finder.projects(in: r) { if name(p) == n { return p }; for s in (try? fm.contentsOfDirectory(atPath: p)) ?? [] where !s.hasPrefix(".") && s != "node_modules" && name(p + "/" + s) == n { return p } } }; return nil
    }
    static func gate(_ path: String, quiet: Double, _ now: Now) -> Gate {
        guard (path as NSString).deletingLastPathComponent == folder, UUID(uuidString: (path as NSString).lastPathComponent) != nil, Finder.isRealFolder(path) else { return .no(L("Ha canviat")) }
        if let u = now.using(path) { return .no(u) }; guard source(path, now.roots) != nil else { return .ask(L("No se sap de quin projecte és")) }
        if ago(Finder.look(path).touched) < quiet { return .no(L("Acabat de fer")) }; return cw_measure(path).product ? .ask(L("Hi ha un instal·lador acabat")) : .ready
    }
    static func project(_ now: Now, _ sizes: Sizes, quiet: Double, light: Bool = false) -> Project? {
        guard Finder.isRealFolder(folder) else { return nil }
        let i = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { UUID(uuidString: $0) != nil }.map { folder + "/" + $0 }.map { p -> Item in let g = gate(p, quiet: quiet, now), s = sizes.size(p, touched: Finder.look(p).touched, busy: !g.allowed, light: light); return Item(path: p, kind: .easBuild, bytes: Int64(s.bytes), apparent: Int64(s.apparent), gate: g, title: source(p, now.roots).map { L("Build de \(($0 as NSString).lastPathComponent)") } ?? L("Build de no se sap què")) }
        return i.isEmpty ? nil : Project(path: folder, items: i.sorted { $0.bytes > $1.bytes }, touched: .distantPast, busy: nil)
    }
}

/// What the autopilot may take. Installed packages of a project stay: only compilations, and whatever agents left outside.
enum Pilot {
    static let builds: Set<Junk> = [.androidBuild, .cxx, .gradle, .iosBuild, .swiftBuild, .rust, .dart, .next, .turbo]
    static func wants(_ i: Item, in p: Project) -> Bool { p.isSpecial || i.kind == .worktree || builds.contains(i.kind) || i.path.contains(Trees.mark) }
    /// An ordinary project is free when no agent is in it, no process uses it and it has been quiet for a while.
    static func free(_ project: String, touched: Date, quiet: Double, _ now: Now) -> String? { if Agents.at(project, now.agents) != nil { return L("Hi ha un agent al projecte") }; if let u = Procs.user(of: project, in: now.ps) { return u }; return ago(max(touched, now.last(project))) < quiet ? L("S'hi acaba de treballar") : nil }
}
