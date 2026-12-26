import AppKit
import CWalk
import SwiftUI

@MainActor final class Model: ObservableObject {
    /// While measuring on real folders nothing may be moved, deleted or stopped, whatever the settings say.
    nonisolated static let readOnly = CommandLine.arguments.contains("--bench")
    nonisolated static let testing = CommandLine.arguments.contains("--selftest")
    @Published private(set) var roots: [String]
    @Published var projects: [Project] = []
    @Published var workers: [Worker] = []
    @Published private(set) var scanning = false
    @Published private(set) var working = false
    let sizes: Sizes
    @Published private(set) var progress = 0.0
    @Published private(set) var lastScan: Date?
    @Published private(set) var free: Int64 = 0
    @Published var selected: String?
    @Published private(set) var message: String?
    @Published private(set) var held: [Held] = []
    @Published private(set) var undoUntil: Date?
    @Published private(set) var log: [Record]
    @Published private(set) var forcing: Set<Proc.ID> = []
    /// Tells the scene which planets are being emptied (or filled back)
    @Published private(set) var meal: (id: Int, projects: Set<String>, back: Bool) = (0, [], false)

    @Published var off: Set<Junk> { didSet { store.set(off.map(\.rawValue), forKey: "off") } }
    @Published var locked: Set<String> { didSet { store.set(Array(locked), forKey: "locked") } }
    @Published var days: Int { didSet { store.set(days, forKey: "days") } }
    @Published var minutes: Int { didSet { store.set(minutes, forKey: "minutes"); look() } }
    @Published var autoDisk: Bool { didSet { store.set(autoDisk, forKey: "autoDisk"); if autoDisk { sweep() } } }
    @Published var autoProcs: Bool { didSet { store.set(autoProcs, forKey: "autoProcs") } }

    /// Every minute: who is working, and what the ones who left forgot.
    @Published var pilot: Bool { didSet { store.set(pilot, forKey: "pilot"); awake(); if pilot && !oldValue { pulse() } } }
    @Published var quiet: Int { didSet { store.set(quiet, forKey: "quiet"); memo.clear(); readAt = [:]; pulse() } }
    @Published private(set) var agents: [Agent] = []
    @Published private(set) var visited: Set<String> = []
    @Published private(set) var lastPulse: Date?
    @Published private(set) var pulsing = false
    let owners = Owners(), memo = Scratch.Memo(); private var readAt: [String: Date] = [:]; private var nap: NSObjectProtocol?
    static var extra: [String] { [Clones.root, Scratch.root, Eas.root] }
    private let store: UserDefaults, support: URL; let undoTime: TimeInterval
    /// The self-test narrows this down to the processes it started itself
    var processes: () -> [Proc] = { Procs.all() }
    private var activity = Activity(), timer: Timer?, purge: Task<Void, Never>?, again = false, asked: [Proc.ID: Date] = [:]
    var watched = false { didSet { if watched != oldValue { pace(); if watched { look(); if lastScan.map({ Date().timeIntervalSince($0) > 600 }) ?? true { scan() } } } } }

    init(store: UserDefaults, support: URL, undoTime: TimeInterval = 60) {
        self.store = store; self.support = support; self.undoTime = undoTime; sizes = Sizes(support.appendingPathComponent("mides.json"))
        roots = store.stringArray(forKey: "roots") ?? []; off = Set((store.stringArray(forKey: "off") ?? []).compactMap(Junk.init)); locked = Set(store.stringArray(forKey: "locked") ?? [])
        days = store.object(forKey: "days") as? Int ?? 14; minutes = store.object(forKey: "minutes") as? Int ?? 60; autoDisk = store.bool(forKey: "autoDisk"); autoProcs = store.bool(forKey: "autoProcs"); pilot = store.bool(forKey: "pilot"); quiet = store.object(forKey: "quiet") as? Int ?? 60
        log = (try? JSONDecoder().decode([Record].self, from: Data(contentsOf: support.appendingPathComponent("historial.json")))) ?? []
        let r = roots + Self.extra; if !Self.readOnly { Task.detached(priority: .background) { r.forEach(Cleaner.purgeLeftovers) } }
        look(); pace(); awake(); if !roots.isEmpty { scan() }
    }
    private func pace() { timer?.invalidate(); let s = watched ? 5.0 : 30; timer = Timer.scheduledTimer(withTimeInterval: s, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.beat() } }; timer?.tolerance = s * 0.2 }
    /// Without this macOS puts a windowless app to sleep and the minute stretches.
    private func awake() { if pilot, nap == nil { nap = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Pilot automàtic") } else if !pilot, let n = nap { ProcessInfo.processInfo.endActivity(n); nap = nil } }
    private func beat() { look(); if pilot || watched, lastPulse.map({ Date().timeIntervalSince($0) >= 55 }) ?? true { pulse() }; if let l = lastScan, Date().timeIntervalSince(l) > 1800, !ProcessInfo.processInfo.isLowPowerModeEnabled { scan() } }

    // ── Workspaces ──
    static var suggestions: [String] { ["apps", "Developer", "Projects", "projects", "dev", "code", "Code", "src", "repos", "git", "Sites", "workspace"].map { NSHomeDirectory() + "/" + $0 }.filter { Finder.isRealFolder($0) }.reduce(into: []) { a, p in let r = (p as NSString).resolvingSymlinksInPath.lowercased(); if !a.contains(where: { $0.lowercased() == r }) { a.append(p) } } }
    func add(_ path: String) {
        let p = real(path); if let no = Finder.refuse(root: p) { message = no; return }
        if roots.contains(where: { p == $0 || p.hasPrefix($0 + "/") }) { message = "Aquesta carpeta ja hi és."; return }
        roots.removeAll { $0.hasPrefix(p + "/") }; roots.append(p); store.set(roots, forKey: "roots"); message = nil; scan()
    }
    func remove(_ p: String) { roots.removeAll { $0 == p }; store.set(roots, forKey: "roots"); projects.removeAll { $0.path.hasPrefix(p + "/") } }
    func root(of p: Project) -> String? { roots.first { p.path.hasPrefix($0 + "/") } }

    // ── What could go ──
    func items(_ p: Project) -> [Item] { p.items.filter { !off.contains($0.kind) } }
    func bytes(_ p: Project) -> Int64 { items(p).reduce(0) { $0 + $1.bytes } }
    /// Why a whole project is left alone, if it is
    func hold(_ p: Project) -> Gate { if p.isSpecial { return locked.contains(p.path) ? .no("No tocar mai") : .ready }; if locked.contains(p.path) { return .no("No tocar mai") }; if let b = p.busy { return .no(b) }; let d = p.idleDays; return d < days ? .ask(d == 0 ? "Hi has treballat avui" : d == 1 ? "Hi has treballat ahir" : "Hi has treballat fa \(d) dies") : .ready }
    func ready(_ p: Project) -> [Item] { hold(p) == .ready ? items(p).filter { $0.gate == .ready } : [] }
    func possible(_ p: Project) -> [Item] { hold(p).allowed ? items(p).filter { $0.gate.allowed } : [] }
    func forPilot(_ p: Project) -> [Item] {
        if locked.contains(p.path) { return [] }; let i = items(p).filter { $0.gate == .ready && Pilot.wants($0, in: p) }; if p.isSpecial { return i }; guard visited.contains(p.path) else { return [] }
        let free = p.busy == nil && Agents.at(p.path, agents) == nil && Date().timeIntervalSince(p.touched) >= Double(quiet) * 60; return free ? i : i.filter { $0.kind == .worktree }
    }
    var pilotBytes: Int64 { projects.reduce(0) { $0 + forPilot($1).reduce(0) { $0 + $1.bytes } } }
    var pilotToday: Int64 { log.filter { $0.auto && Calendar.current.isDateInToday($0.date) }.reduce(0) { $0 + $1.bytes } }
    var shown: [Project] { projects.filter { !items($0).isEmpty }.sorted { bytes($0) > bytes($1) } }
    var total: Int64 { projects.reduce(0) { $0 + bytes($1) } }
    var readyBytes: Int64 { projects.reduce(0) { $0 + ready($1).reduce(0) { $0 + $1.bytes } } }
    var readyCount: Int { projects.filter { !ready($0).isEmpty }.count }
    var idleMemory: UInt64 { workers.filter { $0.gate == .ready }.reduce(0) { $0 + $1.memory } }

    // ── Looking ──
    func look() {
        let f = processes; let r = roots, m = minutes, ag = agents; var a = activity
        Task { let (w, b) = await Task.detached(priority: .utility) { () -> ([Worker], Activity) in let ps = f(); a.note(ps); return (a.workers(ps, roots: r, minutes: m, agents: ag), a) }.value
            activity = b; if workers != w { workers = w }; forcing = forcing.filter { i in w.contains { $0.root == i } }
            if autoProcs || pilot { for x in w where x.gate == .ready && (asked[x.root].map { Date().timeIntervalSince($0) > 600 } ?? true) { asked[x.root] = Date(); stop(x) } } }
    }
    func scan() {
        guard !roots.isEmpty else { return }; if scanning { again = true; return }; scanning = true; progress = 0; let first = projects.isEmpty; let rs = roots, f = processes, sz = sizes, ow = owners, me2 = memo, q = Double(quiet) * 60
        Task {
            let paths = await Task.detached(priority: .utility) { rs.flatMap(Finder.projects) }.value
            let me = self; let (result, now) = await Task.detached(priority: .utility) { () -> ([Project], Now) in
                let ps = f(), now = Now.read(ps, ow, rs), lock = NSLock(); var out: [Project] = [], done = 0
                DispatchQueue.concurrentPerform(iterations: min(4, max(1, paths.count))) { _ in
                    while true {
                        lock.lock(); let i = done; done += 1; lock.unlock(); guard i < paths.count else { return }; let made = Self.read(paths[i], now, sz, q)
                        lock.lock(); out.append(made); let n = out.count, part = first && n % 3 == 0 ? out : []; lock.unlock(); if !part.isEmpty { Task { @MainActor in if me.scanning && part.count > me.projects.count { me.projects = part } } }
                        Task { @MainActor in me.progress = max(me.progress, Double(n) / Double(paths.count)) }
                    }
                }
                sz.save(); return (out.sorted { $0.path < $1.path } + Self.specials(now, sz, q, me2), now)
            }.value
            projects = result.filter { p in p.isSpecial || roots.contains { p.path.hasPrefix($0 + "/") } }; lastScan = Date(); scanning = false; agents = now.agents; visited = now.visited(); lastPulse = Date(); readAt = Dictionary(uniqueKeysWithValues: projects.map { ($0.path, Date()) }); space()
            if again { again = false; scan() } else if autoDisk { sweep() } else { fly() }
        }
    }
    private nonisolated static func specials(_ now: Now, _ sz: Sizes, _ q: Double, _ memo: Scratch.Memo, light: Bool = false) -> [Project] { Clones.folders().map { Clones.project($0, now.ps) } + [Scratch.project(now, sz, quiet: q, memo: memo, light: light), Eas.project(now, sz, quiet: q, light: light)].compactMap { $0 } }
    /// One project, looked at from scratch.
    nonisolated static func read(_ p: String, _ now: Now, _ sz: Sizes, _ q: Double) -> Project {
        let l = Finder.look(p), busy = Procs.user(of: p, in: now.ps); var items = l.found.map { x -> Item in let s = sz.size(x.0, touched: l.touched, busy: busy != nil); return Item(path: x.0, kind: x.1, bytes: Int64(s.bytes), apparent: Int64(s.apparent), gate: Finder.gate(x.0, x.1, project: p, product: s.product)) }.filter { $0.bytes > 0 }
        for t in Trees.folders(p) { let s = sz.size(t, touched: l.touched, busy: busy != nil), inner = items.filter { $0.path.hasPrefix(t + "/") }.reduce(0) { $0 + $1.bytes }; items.append(Item(path: t, kind: .worktree, bytes: max(1, Int64(s.bytes) - inner), apparent: Int64(s.apparent), gate: Trees.gate(t, project: p, quiet: q, now))) }
        return Project(path: p, items: items.sorted { $0.bytes > $1.bytes }, touched: max(l.touched, now.last(p)), busy: busy)
    }
    /// The short round: only what agents touch.
    func pulse() {
        guard !roots.isEmpty, !scanning, !pulsing, lastScan != nil else { return }; pulsing = true; let rs = roots, f = processes, sz = sizes, ow = owners, q = Double(quiet) * 60, me = memo, before = agents, read = readAt, known = Dictionary(projects.map { ($0.path, $0.touched) }, uniquingKeysWith: { a, _ in a })
        Task {
            let (now, fresh) = await Task.detached(priority: .utility) { () -> (Now, [Project]) in let now = Now.read(f(), ow, rs); 
                // A project is read again when its agent has just left or when its wait ends; the full look every half hour sees the rest
                let due = now.visited().filter { p in guard let t = known[p], Agents.at(p, now.agents) == nil else { return false }; guard let r = read[p], Agents.at(p, before) == nil else { return true }; let end = t.addingTimeInterval(q); return end > r && end <= Date() }
                return (now, due.map { Self.read($0, now, sz, q) } + Self.specials(now, sz, q, me, light: true)) }.value
            pulsing = false; lastPulse = Date(); if agents != now.agents { agents = now.agents }; visited = now.visited(); guard !scanning, !working else { return }
            var all = projects.filter { !$0.isSpecial }; for p in fresh where !p.isSpecial { readAt[p.path] = Date(); if let k = all.firstIndex(where: { $0.path == p.path }) { all[k] = p } }; all += fresh.filter(\.isSpecial); if all != projects { projects = all }; space(); fly()
        }
    }
    /// Never cuts short the minute somebody has to undo what was done before.
    private func fly() { guard pilot, held.isEmpty else { return }; take(projects.compactMap { p in let i = forPilot(p); return i.isEmpty ? nil : (p, i) }, who: .pilot(Double(quiet) * 60)) }
    private func space() { if let r = roots.first, let v = try? URL(fileURLWithPath: r).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]), let n = v.volumeAvailableCapacityForImportantUsage { free = n } }

    // ── Acting ──
    func cleanReady() { take(projects.compactMap { p in let i = ready(p); return i.isEmpty ? nil : (p, i) }, who: .hand) }
    func clean(_ p: Project) { take([(p, possible(p))], who: .hand) }
    func clean(_ p: Project, only: Set<String>) { take([(p, possible(p).filter { only.contains($0.path) })], who: .hand) }
    private func sweep() { take(projects.compactMap { p in let i = ready(p); return i.isEmpty ? nil : (p, i) }, who: .days(days)) }
    private func take(_ what: [(Project, [Item])], who: Who) {
        let jobs = what.flatMap { p, i in i.sorted { $0.path.count > $1.path.count }.map { (p, $0) } }; guard !Self.readOnly, !jobs.isEmpty, !working else { return }; working = true; let mine = roots, rs = roots + Self.extra, never = locked, ow = owners, q = Double(quiet) * 60, byHand = who.byHand; message = nil
        Task {
            let r = await Task.detached(priority: .userInitiated) { () -> ([Held], [String]) in
                var ok: [Held] = [], no: [String] = []
                for (p, i) in jobs { guard !never.contains(p.path), let root = rs.first(where: { p.path.hasPrefix($0 + "/") }) else { continue }; do { ok.append(try Cleaner.take(i, project: p.path, root: root, who: who, owners: ow, roots: mine, quiet: q)) } catch { no.append("\(p.name): \((error as? Refusal)?.why ?? "\(error)")") } }
                return (ok, no) }.value; working = false
            if !r.0.isEmpty {
                finish()                                              // an earlier batch no longer waits
                held = r.0; let gone = Set(r.0.map(\.original)); meal = (meal.id + 1, Set(r.0.map(\.project)), false)
                for k in projects.indices { projects[k].items.removeAll { i in gone.contains(i.path) || gone.contains { i.path.hasPrefix($0 + "/") } } }
                undoUntil = Date().addingTimeInterval(undoTime); let t = undoTime
                log.append(contentsOf: r.0.map { Record(date: Date(), project: Project(path: $0.project, items: [], touched: .distantPast, busy: nil).name, kind: $0.item.kind, bytes: $0.item.bytes, auto: !byHand) }); save()
                purge = Task { try? await Task.sleep(nanoseconds: UInt64(t * 1e9)); if !Task.isCancelled { finish() } }
            }
            if let f = r.1.first, byHand || r.0.isEmpty && autoDisk { message = r.1.count == 1 ? "No s'ha tocat \(f)." : "No s'han tocat \(r.1.count) carpetes. \(f)." }
        }
    }
    private func save() { log = Array(log.suffix(500)); try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true); try? JSONEncoder().encode(log).write(to: support.appendingPathComponent("historial.json"), options: .atomic) }
    var heldBytes: Int64 { held.reduce(0) { $0 + $1.item.bytes } }
    func undo() {
        guard !held.isEmpty, !working else { return }; working = true; purge?.cancel(); let h = held; held = []; undoUntil = nil
        Task { let back = await Task.detached(priority: .userInitiated) { h.filter { Cleaner.putBack($0) } }.value; working = false
            meal = (meal.id + 1, Set(back.map(\.project)), true); for x in back { if let k = projects.firstIndex(where: { $0.path == x.project }) { projects[k].items.append(x.item); projects[k].items.sort { $0.bytes > $1.bytes } } }
            log.removeLast(min(log.count, h.count)); save(); let stuck = h.filter { x in !back.contains(x) }; if !stuck.isEmpty { message = "\(stuck.count) ja s'havien tornat a crear i es queden com estan."; let s = stuck; Task.detached(priority: .utility) { s.forEach { _ = Cleaner.purge($0) } } }
            if pilot { pilot = false; message = "He aturat el pilot automàtic perquè has desfet l'última neteja." } else if autoDisk { autoDisk = false; message = "He aturat la neteja automàtica perquè has desfet l'última." } }
    }
    /// Really deletes what is being held.
    func finish() { purge?.cancel(); guard !held.isEmpty else { return }; let h = held; held = []; undoUntil = nil; Task { let bad = await Task.detached(priority: .utility) { h.filter { !Cleaner.purge($0) }.count }.value; if bad > 0 { message = "\(bad) carpetes no s'han pogut esborrar del tot." }; space() } }
    func finishNow() { purge?.cancel(); held.forEach { _ = Cleaner.purge($0) }; held = [] }

    func stop(_ w: Worker) {
        guard !Self.readOnly, w.gate.allowed else { return }; let force = forcing.contains(w.root); guard Procs.terminate(w.root, force: force) else { look(); return }
        Task { try? await Task.sleep(nanoseconds: 3_000_000_000); if Procs.alive(w.root) { forcing.insert(w.root) }; look() }
    }
    func stopIdle() { workers.filter { $0.gate == .ready }.forEach(stop) }
}
func size(_ n: Int64) -> String { if n >= 1_000_000_000 { let g = Double(n) / 1e9; return String(format: g >= 100 ? "%.0f GB" : "%.1f GB", locale: Locale(identifier: "ca"), g) }; let f = ByteCountFormatter(); f.countStyle = .file; f.allowedUnits = n >= 1_000_000_000 ? .useGB : n >= 1_000_000 ? .useMB : .useKB; return f.string(fromByteCount: n) }
