import Darwin
import Foundation

/// What would happen if somebody stopped it. In doubt it is never `safe`.
enum Risk: Int { case safe, care, danger
    var label: String { switch self { case .safe: L("Segur"); case .care: L("Compte"); case .danger: L("Perillós") } }
    var icon: String { switch self { case .safe: "checkmark.circle.fill"; case .care: "exclamationmark.triangle.fill"; case .danger: "xmark.octagon.fill" } }
}
/// Something using the CPU right now: one program, or several equal processes of the same project. Only to look at.
struct Busy: Identifiable, Equatable { let id: String, name: String, project: String?, owner: String?, icon: String, risk: Risk, why: String; var cpu = 0.0, memory: UInt64 = 0, count = 0 }

/// Every process of the Mac, the system's too. The app itself may only read those of its user, and `ps` may read them all.
struct Meter {
    struct Raw: Equatable { let pid: Int32, ppid: Int32, uid: UInt32, time: Double, path: String }
    static let least = 0.05, most = 8
    private var last: [Int32: Raw] = [:], at: Date?
    /// How much of a core each one has used since the last look. Nil the first time, or when two looks are too close to tell.
    mutating func rates(_ l: [Raw], now: Date = Date()) -> [Int32: Double]? {
        if let t = at, now.timeIntervalSince(t) < 1 { return nil }
        defer { last = Dictionary(l.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a }); at = now }; guard let t = at else { return nil }; let dt = now.timeIntervalSince(t)
        return l.reduce(into: [:]) { o, r in if let b = last[r.pid], b.path == r.path, r.time >= b.time { o[r.pid] = (r.time - b.time) / dt } }
    }
    static func read() -> [Raw] {
        let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/ps"); p.arguments = ["-axo", "pid=,ppid=,uid=,time=,comm="]; p.environment = ["LC_ALL": "C"]; p.standardOutput = o; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return [] }; let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return String(decoding: d, as: UTF8.self).split(separator: "\n").compactMap { parse(String($0)) }
    }
    static func parse(_ line: String) -> Raw? {
        let f = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true); guard f.count == 5, let p = Int32(f[0]), let q = Int32(f[1]), let u = UInt32(f[2]) else { return nil }
        var t = 0.0; for x in f[3].split(separator: ":") { guard let v = Double(x) else { return nil }; t = t * 60 + v }; return Raw(pid: p, ppid: q, uid: u, time: t, path: f[4].trimmingCharacters(in: .whitespaces))
    }

    // ── Whose it is ──
    private static let ask: (@convention(c) (Int32) -> Int32)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid").map { unsafeBitCast($0, to: (@convention(c) (Int32) -> Int32).self) }
    /// The app that answers for a process, as in Activity Monitor: the terminal for a command, the browser for one of its pages.
    static func responsible(_ pid: Int32) -> String? { guard let p = ask?(pid), p > 1 else { return nil }; var b = [CChar](repeating: 0, count: 4096); return proc_pidpath(p, &b, 4096) > 0 ? app(String(cString: b)) : nil }
    /// «Google Chrome» for anything inside it. The compilers inside Xcode are tools, not Xcode.
    static func app(_ path: String) -> String? {
        guard ["/Applications/", "/System/Applications/", NSHomeDirectory() + "/Applications/"].contains(where: path.hasPrefix), !path.contains("/Contents/Developer/"), let r = path.range(of: ".app/") else { return nil }; return (String(path[..<r.lowerBound]) as NSString).lastPathComponent
    }
    static func system(_ r: Raw) -> Bool { r.uid != getuid() || ["/System/Library/", "/System/Volumes/", "/System/iOSSupport/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"].contains(where: r.path.hasPrefix) }
    private static let compilers: Set<String> = ["clang", "clang++", "swift-frontend", "swiftc", "swift-build", "ld", "xcodebuild", "XCBBuildService", "SWBBuildService", "cmake", "ninja", "make", "rustc", "cargo", "go", "hermesc", "actool", "ibtool", "dsymutil", "lipo"]
    private static let stores: Set<String> = ["postgres", "mysqld", "mariadbd", "mongod", "redis-server"]

    static func list(_ raws: [Raw], _ rate: [Int32: Double], _ ps: [Proc], workers: [Worker], roots: [String], agents: [Agent], responsible: (Int32) -> String? = Meter.responsible) -> [Busy] {
        let by = Dictionary(ps.map { ($0.id.pid, $0) }, uniquingKeysWith: { a, _ in a }), work = Dictionary(workers.map { ($0.root.pid, $0) }, uniquingKeysWith: { a, _ in a }); var out: [String: Busy] = [:]
        func place(_ p: Proc) -> String? { for s in [p.cwd ?? ""] + p.args { for r in roots where s.hasPrefix(r + "/") { return String(s.dropFirst(r.count + 1).prefix { $0 != "/" }) } }; return nil }
        func occupied(_ j: String?) -> Bool { j.map { j in roots.contains { Agents.at($0 + "/" + j, agents) != nil } } ?? false }
        for r in raws { guard let c = rate[r.pid], c > 0 else { continue }
            var line: [Proc] = [], up = r.pid; while let q = by[up], line.count < 40 { line.append(q); up = q.ppid }        // the process and those above it
            let own = by[r.pid], name = (r.path as NSString).lastPathComponent, project = line.lazy.compactMap(place).first; let b: Busy
            func at(_ s: String) -> String { s + "|" + (project ?? "") }
            if let h = line.first(where: Stale.headless) {
                let home = place(h), why = h.clients > 0 ? L("Hi ha algú connectat") : h.ppid != 1 ? L("El programa que el va obrir encara hi és") : home == nil ? L("No se sap si encara fa falta") : occupied(home) ? L("Hi ha un agent al projecte") : nil
                b = Busy(id: "h\(h.id.pid)", name: Tool.chrome.label, project: home, owner: line.contains(where: Agents.isClaude) ? "Claude Code" : nil, icon: Tool.chrome.icon, risk: why == nil ? .safe : .care, why: why ?? L("Ningú no el fa servir"))
            } else if r.path.contains("/WebKit.framework/") || app(r.path) != nil, let a = app(r.path) ?? responsible(r.pid) {
                b = Busy(id: "a" + a, name: a, project: nil, owner: nil, icon: "macwindow", risk: .care, why: L("Una app oberta: pots perdre el que no hagis desat"))
            } else if system(r) {
                b = Busy(id: "s" + name, name: name, project: nil, owner: "macOS", icon: "gearshape.fill", risk: .danger, why: L("Del sistema: pots penjar el Mac o tancar-te la sessió"))
            } else if let q = own, Agents.isClaude(q) || q.name == "codex" {
                b = Busy(id: "c\(r.pid)", name: q.name == "codex" ? "Codex" : "Claude Code", project: project, owner: responsible(r.pid), icon: "sparkle", risk: .care, why: L("Una sessió d'agent: en tallaries la feina"))
            } else {
                let who = line.contains(where: Agents.isClaude) ? "Claude Code" : responsible(r.pid)
                if stores.contains(name) { b = Busy(id: at("d" + name), name: name, project: project, owner: who, icon: "cylinder.fill", risk: .danger, why: L("Una base de dades: podries perdre dades")) }
                else if compilers.contains(name) { b = Busy(id: at("t" + name), name: name, project: project, owner: who, icon: "hammer.fill", risk: .care, why: L("Compila: caldria tornar a començar")) }
                else if let w = line.lazy.compactMap({ work[$0.id.pid] }).first { b = Busy(id: "w\(w.root.pid)", name: w.title, project: w.project ?? project, owner: who, icon: w.tool.icon, risk: w.gate == .ready ? .safe : .care, why: w.gate.why ?? L("Ningú no el fa servir")) }
                else { let n = name.hasPrefix("qemu-system") ? L("Emulador d'Android") : own.map { Stale.name($0) ?? L("Ordre d'un agent") } ?? name; b = Busy(id: at("t" + n), name: n, project: project, owner: who, icon: "terminal.fill", risk: .care, why: L("No se sap si encara fa falta")) }
            }
            var x = out[b.id] ?? b; x.cpu += c; x.memory += own?.memory ?? 0; x.count += 1; out[b.id] = x
        }
        return Array(out.values.filter { $0.cpu >= least }.sorted { ($0.cpu, $1.id) > ($1.cpu, $0.id) }.prefix(most))
    }
}
