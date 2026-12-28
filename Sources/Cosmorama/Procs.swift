import Darwin
import Foundation

struct Proc: Equatable {
    struct ID: Hashable { let pid: Int32, start: UInt64 }      // macOS reuses pids; pid + start time does not repeat
    var id: ID, ppid: Int32, path: String, args: [String], cwd: String?, memory: UInt64 = 0, cpu: Double = 0, listening: Set<UInt16> = [], connected = 0, clients = 0, open: [String] = []
    var name: String { (path as NSString).lastPathComponent }
}
enum Tool: String, CaseIterable, Codable { case metro, server, gradle, kotlin, watchman, chrome, script
    var label: String { switch self { case .metro: "Metro"; case .server: L("Servidor web"); case .gradle: "Gradle"; case .kotlin: "Kotlin"; case .watchman: "Watchman"; case .chrome: L("Chrome sense finestra"); case .script: L("Ordre d'un agent") } }
    var icon: String { switch self { case .metro: "bolt.fill"; case .server: "globe"; case .gradle: "hammer.fill"; case .kotlin: "k.square.fill"; case .watchman: "eye.fill"; case .chrome: "macwindow"; case .script: "terminal.fill" } }
}
/// A development process with all its children.
struct Worker: Identifiable, Equatable { let root: Proc.ID, tool: Tool, project: String?, memory: UInt64, idle: TimeInterval, gate: Gate; var id: Proc.ID { root }
    /// Only for what an agent left running: its children, which are stopped with it, what it is called and how busy it is.
    var stale = false, family: [Proc.ID] = [], name: String? = nil, cpu = 0.0
    var title: String { name ?? tool.label }
}

/// What an agent started and never stopped: scripts, small servers, headless browsers. Nobody can be sure they are not needed, so only a person stops them.
enum Stale {
    static let age: TimeInterval = 86_400
    /// Proof that an agent started it: the shell Claude Code opens for each command, or its folder for temporary files. Standing in a project is not enough.
    static func byAgent(_ p: Proc) -> Bool {
        func temporary(_ s: String) -> Bool { s.contains("/tmp/claude-\(getuid())/") }
        return p.cwd.map { temporary($0 + "/") } == true || p.args.contains { temporary($0) || $0.contains("/.claude/shell-snapshots/") }
    }
    static func headless(_ p: Proc) -> Bool { p.args.contains { $0 == "--headless" || $0.hasPrefix("--headless=") } && ["Google Chrome", "Chromium", "chrome", "chrome-headless-shell", "Google Chrome for Testing", "Microsoft Edge", "Brave Browser"].contains(p.name) && !p.args.contains { $0.hasPrefix("--type=") } }
    static func tool(_ p: Proc, parent: Proc?, now: Date) -> Tool? {
        guard p.id.pid != getpid(), now.timeIntervalSince1970 - Double(p.id.start) / 1e6 > age, Procs.tool(p) == nil, !Agents.isClaude(p), p.name != "codex" else { return nil }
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
        var locals: [UInt16] = []; let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0), st = MemoryLayout<proc_fdinfo>.stride; if bytes > 0 {
            var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / st + 16); let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * st))
            for f in fds.prefix(Int(max(0, got)) / st) {
                if f.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
                    var s = socket_fdinfo(); let n = Int32(MemoryLayout<socket_fdinfo>.size); guard proc_pidfdinfo(pid, f.proc_fd, PROC_PIDFDSOCKETINFO, &s, n) == n, s.psi.soi_kind == Int32(SOCKINFO_TCP) else { continue }
                    let t = s.psi.soi_proto.pri_tcp; if t.tcpsi_state == Int32(TSI_S_LISTEN) { p.listening.insert(UInt16(bigEndian: UInt16(truncatingIfNeeded: t.tcpsi_ini.insi_lport))) } else if t.tcpsi_state == Int32(TSI_S_ESTABLISHED) { p.connected += 1; locals.append(UInt16(bigEndian: UInt16(truncatingIfNeeded: t.tcpsi_ini.insi_lport))) }
                } else if f.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) { var w = vnode_fdinfowithpath(); let n = Int32(MemoryLayout<vnode_fdinfowithpath>.size); if proc_pidfdinfo(pid, f.proc_fd, PROC_PIDFDVNODEPATHINFO, &w, n) == n { p.open.append(text(&w.pvip.vip_path)) } }
            }
        }
        p.clients = locals.filter(p.listening.contains).count; return p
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
    private var seen: [Proc.ID: (cpu: Double, at: Date, active: Date)] = [:], rate: [Proc.ID: Double] = [:]
    mutating func note(_ ps: [Proc], now: Date = Date()) {
        var new: [Proc.ID: (cpu: Double, at: Date, active: Date)] = [:]; rate = [:]
        for p in ps { if let o = seen[p.id] { let dt = max(0.5, now.timeIntervalSince(o.at)); rate[p.id] = max(0, p.cpu - o.cpu) / dt; new[p.id] = (p.cpu, now, (p.cpu - o.cpu) / dt > 0.02 ? now : o.active) } else { new[p.id] = (p.cpu, now, now) } }
        seen = new
    }
    func idle(_ i: Proc.ID, now: Date = Date()) -> TimeInterval { seen[i].map { now.timeIntervalSince($0.active) } ?? 0 }

    func workers(_ ps: [Proc], roots: [String], minutes: Int, agents: [Agent] = [], now: Date = Date()) -> [Worker] {
        let kids = Dictionary(grouping: ps, by: \.ppid), by = Dictionary(ps.map { ($0.id.pid, $0) }, uniquingKeysWith: { a, _ in a }); var out: [Worker] = []
        for p in ps { guard let t = Procs.tool(p) else { continue }
            if let q = by[p.ppid], Procs.tool(q) == t { continue }                                                            // the parent already stands for both
            var family = [p], k = 0; while k < family.count && family.count < 500 { family += kids[family[k].id.pid] ?? []; k += 1 }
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
            out.append(Worker(root: p.id, tool: t, project: project, memory: family.reduce(0) { $0 + $1.memory }, idle: quiet, gate: g))
        }
        for p in ps { let boss = by[p.ppid]; guard let t = Stale.tool(p, parent: boss, now: now) else { continue }
            var family = [p], k = 0; while k < family.count && family.count < 500 { family += kids[family[k].id.pid] ?? []; k += 1 }
            let place = p.cwd ?? "", root = roots.first { place.hasPrefix($0 + "/") }, project = root.map { String(place.dropFirst($0.count + 1).prefix { $0 != "/" }) }, h = Int(now.timeIntervalSince1970 - Double(p.id.start) / 1e6) / 3600, old = L("En marxa fa \(h / 24) d \(h % 24) h")
            let g: Gate = family.contains { $0.clients > 0 } && t != .chrome ? .no(L("Hi ha algú connectat")) : .ask(boss.map(Agents.isClaude) == true ? L("\(old), dins d'una sessió oberta") : old)
            out.append(Worker(root: p.id, tool: t, project: project, memory: family.reduce(0) { $0 + $1.memory }, idle: family.map { idle($0.id, now: now) }.min() ?? 0, gate: g, stale: true, family: family.dropFirst().map(\.id), name: Stale.name(p), cpu: family.reduce(0) { $0 + (rate[$1.id] ?? 0) }))
        }
        return out.sorted { $0.memory > $1.memory }
    }
}
