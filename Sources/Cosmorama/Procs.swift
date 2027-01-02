import Darwin
import Foundation

struct Proc: Equatable {
    struct ID: Hashable { let pid: Int32, start: UInt64 }      // macOS reuses pids; pid + start time does not repeat
    var id: ID, ppid: Int32, path: String, args: [String], cwd: String?, memory: UInt64 = 0, cpu: Double = 0, listening: Set<UInt16> = [], connected = 0, clients = 0, open: [String] = []
    /// Ports of its own end of each connection, and those of whoever is connected to it.
    var ends: Set<UInt16> = [], callers: Set<UInt16> = []
    var name: String { (path as NSString).lastPathComponent }
}
enum Tool: String, CaseIterable, Codable { case metro, server, gradle, kotlin, watchman, chrome, script, firebase, android, xcode, query
    var label: String { switch self { case .metro: "Metro"; case .server: L("Servidor web"); case .gradle: "Gradle"; case .kotlin: "Kotlin"; case .watchman: "Watchman"; case .chrome: L("Chrome sense finestra"); case .script: L("Ordre d'un agent"); case .firebase: L("Emulador de Firebase"); case .android: L("Emulador d'Android"); case .xcode: L("Proves o compilació d'Xcode"); case .query: L("Ordre penjada") } }
    var icon: String { switch self { case .metro: "bolt.fill"; case .server: "globe"; case .gradle: "hammer.fill"; case .kotlin: "k.square.fill"; case .watchman: "eye.fill"; case .chrome: "macwindow"; case .script: "terminal.fill"; case .firebase: "flame.fill"; case .android: "iphone.gen3"; case .xcode: "checkmark.seal.fill"; case .query: "hourglass" } }
}
/// A development process with all its children.
struct Worker: Identifiable, Equatable { let root: Proc.ID, tool: Tool, project: String?, memory: UInt64, idle: TimeInterval, gate: Gate; var id: Proc.ID { root }
    /// Only for what an agent left running: its children, which are stopped with it, what it is called and how busy it is.
    var stale = false, family: [Proc.ID] = [], name: String? = nil, cpu = 0.0
    /// A headless browser nobody uses that has been burning CPU or keeps the real one from opening. The only thing left by an agent that the autopilot stops.
    var stuck = false
    /// The app that does not open because of it: macOS takes this process for the app, and it has no windows to show.
    var blocks: String? = nil
    var title: String { name ?? tool.label }
}

/// What an agent started and never stopped: scripts, small servers, headless browsers. Nobody can be sure they are not needed, so only a person stops them, except for a stuck browser.
enum Stale {
    static let age: TimeInterval = 86_400
    /// More than this part of a core, children included, for this long without a rest: it is listed without waiting for a day.
    static let load = 0.2, burning: TimeInterval = 1800
    /// A headless copy of an installed browser with nobody above it. Clicking the icon wakes this one up instead of opening a window.
    static let settled: TimeInterval = 600, resting: TimeInterval = 1800
    static func blocks(_ p: Proc) -> String? { p.ppid == 1 && headless(p) ? Meter.app(p.path) : nil }
    static func orphan(_ p: Proc) -> Bool { p.ppid == 1 && (headless(p) || byAgent(p)) }
    /// Proof that an agent started it: the shell Claude Code opens for each command, or its folder for temporary files. Standing in a project is not enough.
    static func byAgent(_ p: Proc) -> Bool {
        func temporary(_ s: String) -> Bool { s.contains("/tmp/claude-\(getuid())/") }
        return p.cwd.map { temporary($0 + "/") } == true || p.args.contains { temporary($0) || $0.contains("/.claude/shell-snapshots/") }
    }
    static func headless(_ p: Proc) -> Bool { p.args.contains { $0 == "--headless" || $0.hasPrefix("--headless=") } && ["Google Chrome", "Chromium", "chrome", "chrome-headless-shell", "Google Chrome for Testing", "Microsoft Edge", "Brave Browser"].contains(p.name) && !p.args.contains { $0.hasPrefix("--type=") } }
    static func tool(_ p: Proc, parent: Proc?, hot: TimeInterval = 0, now: Date) -> Tool? {
        let old = now.timeIntervalSince1970 - Double(p.id.start) / 1e6
        guard p.id.pid != getpid(), old > age || (hot >= burning && orphan(p)) || (old > settled && blocks(p) != nil), Procs.tool(p) == nil, !Agents.isClaude(p), p.name != "codex" else { return nil }
        guard p.ppid == 1 || parent.map(Agents.isClaude) == true else { return nil }        // anything else has somebody looking after it
        return headless(p) ? .chrome : byAgent(p) ? .script : nil
    }
    /// «seed.mts», «http.server»: what a person would recognise. Nil when there is nothing better than the kind.
    static func name(_ p: Proc) -> String? {
        if headless(p) || p.args.contains(where: { $0.contains("/.claude/shell-snapshots/") }) { return nil }
        let words = Array(p.args.dropFirst()), n = p.name.lowercased(); var s = p.name
        if n.hasPrefix("python"), let m = words.firstIndex(of: "-m"), m + 1 < words.count { s = words[m + 1] }
        else if ["node", "bun", "deno", "ruby", "perl", "bash", "sh", "zsh"].contains(n) || n.hasPrefix("python"), let f = words.first(where: { !$0.hasPrefix("-") && $0.range(of: "[.][a-z]{1,4}$", options: .regularExpression) != nil }) { s = (f as NSString).lastPathComponent }
        return p.listening.min().map { L("\(s), port \(String($0))") } ?? s
    }
}

enum Procs {
    static func all() -> [Proc] { pids().compactMap(read) }
    private static let lock = NSLock(); private static var recent: (at: Date, ps: [Proc])?
    /// Read at most half a second ago: many folders are checked one after the other.
    static func fresh() -> [Proc] { lock.lock(); defer { lock.unlock() }; if let r = recent, Date().timeIntervalSince(r.at) < 0.5 { return r.ps }; let t = Date(), ps = all(); recent = (t, ps); return ps }
    static func start(of pid: Int32) -> UInt64? { info(pid).map(start) }
    static func alive(_ i: Proc.ID) -> Bool { guard let b = info(i.pid) else { return false }; return start(b) == i.start && b.pbi_status != UInt32(SZOMB) }

    /// Who is using a project: anything standing in it, holding one of its files, or started with one of its paths.
    static func user(of project: String, in ps: [Proc]) -> String? {
        func inside(_ s: String) -> Bool { s == project || s.hasPrefix(project + "/") }
        for p in ps where p.id.pid != getpid() && p.name != "watchman" {
            if p.cwd.map(inside) == true || inside(p.path) || p.open.contains(where: inside) || p.args.contains(where: { a in inside(a) || a.split(separator: "=").last.map { inside(String($0)) } == true }) { return p.name.isEmpty ? L("En ús: un procés") : L("En ús: \(p.name)") }
        }
        return nil
    }
    static func tool(_ p: Proc) -> Tool? {
        let a = p.args.dropFirst().joined(separator: " ")
        if p.name == "watchman" { return a.contains("--foreground") || p.ppid == 1 ? .watchman : nil }
        if p.name == "java" { return a.contains("org.gradle.launcher.daemon.bootstrap.GradleDaemon") ? .gradle : a.contains("KotlinCompileDaemon") ? .kotlin : nil }
        guard ["node", "bun", "deno"].contains(p.name) else { return nil }
        let words = p.args.dropFirst(), script = words.first { !$0.hasPrefix("-") } ?? "", s = (script as NSString).lastPathComponent
        if words.contains("export") || words.contains("build") || words.contains("export:embed") { return nil }       // finishing a job, not serving
        if (script.contains("@expo/cli") || s == "expo" || s == "react-native" || s == "cli.js" && script.contains("react-native")) && words.contains("start") || s == "metro" { return .metro }
        if ["vite", "vite.js", "next", "astro", "webpack-dev-server", "react-scripts", "nuxt", "http-server", "serve"].contains(s) || (a.contains("next-server") && !p.listening.isEmpty) { return .server }
        return nil
    }
    static func terminate(_ i: Proc.ID, force: Bool = false) -> Bool { guard !Model.readOnly, i.pid > 1, alive(i) else { return false }; return kill(i.pid, force ? SIGKILL : SIGTERM) == 0 }

    // ── Reading from the system ──
    private static func pids() -> [Int32] { let n = proc_listallpids(nil, 0); guard n > 0 else { return [] }; var a = [Int32](repeating: 0, count: Int(n) + 128); let g = proc_listallpids(&a, Int32(a.count * 4)); return a.prefix(Int(max(0, g))).filter { $0 > 1 } }
    private static func info(_ pid: Int32) -> proc_bsdinfo? { var i = proc_bsdinfo(); let n = Int32(MemoryLayout<proc_bsdinfo>.size); return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, n) == n ? i : nil }
    private static func start(_ i: proc_bsdinfo) -> UInt64 { i.pbi_start_tvsec * 1_000_000 + i.pbi_start_tvusec }
    private static let tick: Double = { var t = mach_timebase_info_data_t(); mach_timebase_info(&t); return Double(t.numer) / Double(t.denom) / 1e9 }()
    private static func text<T>(_ t: inout T) -> String { withUnsafePointer(to: &t) { $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout<T>.size) { String(cString: $0) } } }
    private static func read(_ pid: Int32) -> Proc? {
        guard let b = info(pid), b.pbi_uid == getuid(), b.pbi_status != UInt32(SZOMB) else { return nil }
        var u = rusage_info_v2(); let ok = withUnsafeMutablePointer(to: &u) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) } } == 0
        var buf = [CChar](repeating: 0, count: 4096); proc_pidpath(pid, &buf, 4096)
        var v = proc_vnodepathinfo(); let vn = Int32(MemoryLayout<proc_vnodepathinfo>.size), cwd = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &v, vn) == vn ? text(&v.pvi_cdir.vip_path) : ""
        var p = Proc(id: .init(pid: pid, start: start(b)), ppid: Int32(b.pbi_ppid), path: String(cString: buf), args: arguments(pid), cwd: cwd.isEmpty ? nil : cwd, memory: ok ? u.ri_phys_footprint : 0, cpu: ok ? Double(u.ri_user_time + u.ri_system_time) * tick : 0)
        var locals: [(own: UInt16, other: UInt16)] = []; let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0), st = MemoryLayout<proc_fdinfo>.stride; if bytes > 0 {
            var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / st + 16); let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * st))
            for f in fds.prefix(Int(max(0, got)) / st) {
                if f.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
                    var s = socket_fdinfo(); let n = Int32(MemoryLayout<socket_fdinfo>.size); guard proc_pidfdinfo(pid, f.proc_fd, PROC_PIDFDSOCKETINFO, &s, n) == n, s.psi.soi_kind == Int32(SOCKINFO_TCP) else { continue }
                    let t = s.psi.soi_proto.pri_tcp; if t.tcpsi_state == Int32(TSI_S_LISTEN) { p.listening.insert(UInt16(bigEndian: UInt16(truncatingIfNeeded: t.tcpsi_ini.insi_lport))) } else if t.tcpsi_state == Int32(TSI_S_ESTABLISHED) { p.connected += 1; locals.append((UInt16(bigEndian: UInt16(truncatingIfNeeded: t.tcpsi_ini.insi_lport)), UInt16(bigEndian: UInt16(truncatingIfNeeded: t.tcpsi_ini.insi_fport)))) }
                } else if f.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) { var w = vnode_fdinfowithpath(); let n = Int32(MemoryLayout<vnode_fdinfowithpath>.size); if proc_pidfdinfo(pid, f.proc_fd, PROC_PIDFDVNODEPATHINFO, &w, n) == n { p.open.append(text(&w.pvip.vip_path)) } }
            }
        }
        let calls = locals.filter { p.listening.contains($0.own) }; p.clients = calls.count; p.callers = Set(calls.map(\.other)); p.ends = Set(locals.map(\.own)); return p
    }
    private static func arguments(_ pid: Int32) -> [String] {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid], n = 0; guard sysctl(&mib, 3, nil, &n, nil, 0) == 0, n > 4 else { return [] }
        var b = [UInt8](repeating: 0, count: n); guard sysctl(&mib, 3, &b, &n, nil, 0) == 0, n > 4 else { return [] }
        let argc = Int(b.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }); var i = 4; while i < n && b[i] != 0 { i += 1 }; while i < n && b[i] == 0 { i += 1 }
        var out: [String] = []; while out.count < argc && i < n { var j = i; while j < n && b[j] != 0 { j += 1 }; out.append(String(decoding: b[i..<j], as: UTF8.self)); i = j + 1 }; return out
    }
}

/// Remembers when each process last did something. Idle time only counts while the app is watching.
struct Activity {
    private var seen: [Proc.ID: (cpu: Double, at: Date, active: Date)] = [:], rate: [Proc.ID: Double] = [:], hot: [Proc.ID: Date] = [:]
    mutating func note(_ ps: [Proc], now: Date = Date()) {
        var new: [Proc.ID: (cpu: Double, at: Date, active: Date)] = [:]; rate = [:]
        for p in ps { if let o = seen[p.id] { let dt = max(0.5, now.timeIntervalSince(o.at)); rate[p.id] = max(0, p.cpu - o.cpu) / dt; new[p.id] = (p.cpu, now, (p.cpu - o.cpu) / dt > 0.02 ? now : o.active) } else { new[p.id] = (p.cpu, now, now) } }
        seen = new; let kids = Dictionary(grouping: ps, by: \.ppid); var burning: [Proc.ID: Date] = [:]
        for p in ps where Stale.orphan(p) && load(Self.family(p, kids)) > Stale.load { burning[p.id] = hot[p.id] ?? now }; hot = burning
    }
    private static func family(_ p: Proc, _ kids: [Int32: [Proc]]) -> [Proc] { var f = [p], k = 0; while k < f.count && f.count < 500 { f += kids[f[k].id.pid] ?? []; k += 1 }; return f }
    private func load(_ family: [Proc]) -> Double { family.reduce(0) { $0 + (rate[$1.id] ?? 0) } }
    /// Who is connected to it, and from which project: «Codex (brumar)». Nil when it cannot be told.
    private static func caller(_ family: [Proc], _ ps: [Proc], _ by: [Int32: Proc], _ roots: [String]) -> String? {
        let ports = family.reduce(into: Set<UInt16>()) { $0.formUnion($1.callers) }, own = Set(family.map(\.id)); guard !ports.isEmpty, let c = ps.first(where: { !own.contains($0.id) && !$0.ends.isDisjoint(with: ports) }) else { return nil }
        var line: [Proc] = [], up = c.id.pid; while let q = by[up], line.count < 40 { line.append(q); up = q.ppid }
        let name = line.contains(where: Agents.isClaude) ? "Claude Code" : line.contains { $0.name == "codex" } ? "Codex" : Stale.name(c) ?? c.name
        return name + (line.lazy.compactMap { q in project(q.cwd ?? "", roots) }.first.map { " (\(($0 as NSString).lastPathComponent))" } ?? "")
    }
    private static func project(_ s: String, _ roots: [String]) -> String? { roots.first { s.hasPrefix($0 + "/") }.map { r in r + "/" + s.dropFirst(r.count + 1).prefix { $0 != "/" } } }
    /// Every project it has to do with: where it stands and the folders it was started with.
    private static func homes(_ p: Proc, _ roots: [String]) -> Set<String> { Set(([p.cwd ?? ""] + p.args.map { a in a.hasPrefix("-") ? String(a.drop { $0 != "=" }.dropFirst()) : a }).compactMap { project($0, roots) }) }
    func idle(_ i: Proc.ID, now: Date = Date()) -> TimeInterval { seen[i].map { now.timeIntervalSince($0.active) } ?? 0 }

    func workers(_ ps: [Proc], roots: [String], minutes: Int, agents: [Agent] = [], kept: Set<String> = [], turns: Turns = Turns(), now: Date = Date()) -> [Worker] {
        let kids = Dictionary(grouping: ps, by: \.ppid), by = Dictionary(ps.map { ($0.id.pid, $0) }, uniquingKeysWith: { a, _ in a }); var out: [Worker] = []
        for p in ps { guard let t = Procs.tool(p) else { continue }
            if let q = by[p.ppid], Procs.tool(q) == t { continue }                                                            // the parent already stands for both
            let family = Self.family(p, kids)
            let place = p.cwd ?? "", root = roots.first { place.hasPrefix($0 + "/") }, project = root.map { String(place.dropFirst($0.count + 1).prefix { $0 != "/" }) }
            let quiet = family.map { idle($0.id, now: now) }.min() ?? 0; var up = p.ppid, claude = false, hops = 0; while let q = by[up], hops < 40 { if Agents.isClaude(q) { claude = true }; up = q.ppid; hops += 1 }
            let g: Gate
            if family.contains(where: { $0.connected > 0 }) && t != .gradle && t != .kotlin && t != .watchman { g = .no(L("Hi ha algú connectat")) }
            else if (t == .gradle || t == .kotlin) && family.count > 1 && family.dropFirst().contains(where: { Procs.tool($0) == nil }) { g = .no(L("Compilant ara")) }
            else if quiet < Double(minutes) * 60 { g = quiet < 60 ? .no(L("Treballant fa un moment")) : .ask(L("Quiet fa \(Int(quiet / 60)) min")) }
            else if claude { g = .ask(L("L'ha obert una sessió de Claude")) }
            else if let r = root, let j = project, Agents.at(r + "/" + j, agents) != nil { g = .ask(L("Hi ha un agent al projecte")) }
            else if t == .watchman && p.memory < 300_000_000 { g = .ask(L("Gasta poc: es pot quedar")) }
            else { g = .ready }
            out.append(Worker(root: p.id, tool: t, project: project, memory: family.reduce(0) { $0 + $1.memory }, idle: quiet, gate: g, cpu: load(family)))
        }
        for p in ps { let boss = by[p.ppid], burnt = hot[p.id].map { now.timeIntervalSince($0) } ?? 0; let lived = now.timeIntervalSince1970 - Double(p.id.start) / 1e6
            if let q = Left.query(p) {
                guard lived >= Left.hung, boss.flatMap(Left.query) == nil else { continue }
                let f = Self.family(p, kids), rest = f.map { idle($0.id, now: now) }.min() ?? 0, place = p.cwd ?? "", root = roots.first { place.hasPrefix($0 + "/") }
                out.append(Worker(root: p.id, tool: .query, project: root.map { String(place.dropFirst($0.count + 1).prefix { $0 != "/" }) }, memory: f.reduce(0) { $0 + $1.memory }, idle: rest, gate: rest >= Left.hung ? .ready : .ask(L("En marxa fa \(Int(lived / 60)) min")), family: f.dropFirst().map(\.id), name: q, cpu: load(f)))
                continue
            }
            let left = Left.tool(p); if let left, lived < Left.age || turns.hold(left, p) { continue }
            guard let t = left ?? Stale.tool(p, parent: boss, hot: burnt, now: now) else { continue }
            let family = Self.family(p, kids), burning = burnt >= Stale.burning, blocks = Stale.blocks(p), rest = family.map { idle($0.id, now: now) }.min() ?? 0, clients = family.contains { $0.clients > 0 }
            let place = p.cwd ?? "", root = roots.first { place.hasPrefix($0 + "/") }, project = root.map { String(place.dropFirst($0.count + 1).prefix { $0 != "/" }) }, h = Int(now.timeIntervalSince1970 - Double(p.id.start) / 1e6) / 3600
            let old = blocks.map { L("Impedeix obrir \($0)") } ?? (burning ? L("Gasta CPU sense parar fa \(Int(burnt / 60)) min") : L("En marxa fa \(h / 24) d \(h % 24) h"))
            let homes = Self.homes(p, roots), stuck = t == .chrome && (burning || (blocks != nil && rest >= Stale.resting)) && !clients && project != nil && homes.allSatisfy { !kept.contains($0) && Agents.at($0, agents) == nil }
            let g: Gate
            if clients && t != .chrome && t != .android && t != .xcode { g = .no(L("Hi ha algú connectat")) }
            else if clients && t == .chrome { g = .ask(Self.caller(family, ps, by, roots).map { L("\(old), i hi està connectat \($0)") } ?? L("\(old), i hi ha algú connectat")) }
            else { g = .ask(boss.map(Agents.isClaude) == true ? L("\(old), dins d'una sessió oberta") : old) }
            out.append(Worker(root: p.id, tool: t, project: project, memory: family.reduce(0) { $0 + $1.memory }, idle: rest, gate: g, stale: true, family: family.dropFirst().map(\.id), name: left == nil ? Stale.name(p) : nil, cpu: load(family), stuck: stuck, blocks: blocks))
        }
        return out.sorted { $0.memory > $1.memory }
    }
}
