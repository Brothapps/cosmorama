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
    @Published private(set) var rounds: [Round]
    @Published private(set) var health: Health?
    let bell: Bell, attic: Attic
    private let diary: Diary; private var heldRound: UUID?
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
    /// Whether agents and processes have been looked for at least once
    @Published private(set) var looked = false
    @Published private(set) var visited: Set<String> = []
    @Published private(set) var lastPulse: Date?
    @Published private(set) var pulsing = false
    let owners = Owners(), memo = Scratch.Memo(); private var readAt: [String: Date] = [:]; private var nap: NSObjectProtocol?
    static var extra: [String] { [Clones.root, Scratch.root, Eas.root] }
    private let store: UserDefaults, support: URL; let undoTime: TimeInterval
    /// The self-test narrows this down to the processes it started itself
    var processes: () -> [Proc] = { Procs.all() }
    /// What uses the CPU now, read only while somebody is looking at it. Nil until it has been measured.
    @Published private(set) var busy: [Busy]?
    var measuring = false { didSet { if measuring != oldValue { meter = Meter(); busy = nil; if measuring { look() } } } }
    private var meter = Meter()
    private var activity = Activity(), timer: Timer?, purge: Task<Void, Never>?, again = false, asked: [Proc.ID: Date] = [:]
    var watched = false { didSet { if watched != oldValue { pace(); if !watched { meter = Meter(); busy = nil }; if watched { look(); if lastScan.map({ Date().timeIntervalSince($0) > 600 }) ?? true { scan() } } } } }

    init(store: UserDefaults, support: URL, undoTime: TimeInterval = 60) {
        self.store = store; self.support = support; self.undoTime = undoTime; sizes = Sizes(support.appendingPathComponent("mides.json"))
        roots = store.stringArray(forKey: "roots") ?? []; off = Set((store.stringArray(forKey: "off") ?? []).compactMap(Junk.init)); locked = Set(store.stringArray(forKey: "locked") ?? [])
        days = store.object(forKey: "days") as? Int ?? 14; minutes = store.object(forKey: "minutes") as? Int ?? 60; autoDisk = store.bool(forKey: "autoDisk"); autoProcs = store.bool(forKey: "autoProcs"); pilot = store.bool(forKey: "pilot"); quiet = store.object(forKey: "quiet") as? Int ?? 60
        bell = Bell(store); attic = Attic(support); diary = Diary(support); rounds = diary.load(byPilot: store.object(forKey: "autoDisk") == nil)
        let r = roots + Self.extra; if !Self.readOnly { Task.detached(priority: .background) { r.forEach(Cleaner.purgeLeftovers) } }
        bell.changed = { [weak self] in self?.awake() }; look(); pace(); awake(); if !roots.isEmpty { scan() }
    }
    private func pace() { timer?.invalidate(); let s = watched ? 5.0 : 30; timer = Timer.scheduledTimer(withTimeInterval: s, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.beat() } }; timer?.tolerance = s * 0.2 }
    /// Without this macOS puts a windowless app to sleep and the minute stretches.
    private func awake() { let need = pilot || !bell.on.isEmpty; if need, nap == nil { nap = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Vigila els agents") } else if !need, let n = nap { ProcessInfo.processInfo.endActivity(n); nap = nil } }
    private func beat() { look(); attic.beat(roots, processes); if pilot || watched, lastPulse.map({ Date().timeIntervalSince($0) >= 55 }) ?? true { pulse() }; if let l = lastScan, Date().timeIntervalSince(l) > 1800, !ProcessInfo.processInfo.isLowPowerModeEnabled { scan() } }

    // ── Workspaces ──
    static var suggestions: [String] { ["apps", "Developer", "Projects", "projects", "dev", "code", "Code", "src", "repos", "git", "Sites", "workspace"].map { NSHomeDirectory() + "/" + $0 }.filter { Finder.isRealFolder($0) }.reduce(into: []) { a, p in let r = (p as NSString).resolvingSymlinksInPath.lowercased(); if !a.contains(where: { $0.lowercased() == r }) { a.append(p) } } }
    func add(_ path: String) {
        let p = real(path); if let no = Finder.refuse(root: p) { message = no; return }
        if roots.contains(where: { p == $0 || p.hasPrefix($0 + "/") }) { message = L("Aquesta carpeta ja hi és."); return }
        roots.removeAll { $0.hasPrefix(p + "/") }; roots.append(p); store.set(roots, forKey: "roots"); message = nil; scan()
    }
    func remove(_ p: String) { roots.removeAll { $0 == p }; store.set(roots, forKey: "roots"); projects.removeAll { $0.path.hasPrefix(p + "/") } }
    func root(of p: Project) -> String? { roots.first { p.path.hasPrefix($0 + "/") } }

    // ── What could go ──
    func items(_ p: Project) -> [Item] { p.items.filter { !off.contains($0.kind) } }
    func bytes(_ p: Project) -> Int64 { items(p).reduce(0) { $0 + $1.bytes } }
    /// Why a whole project is left alone, if it is
    func hold(_ p: Project) -> Gate { if p.isSpecial { return locked.contains(p.path) ? .no(L("No tocar mai")) : .ready }; if locked.contains(p.path) { return .no(L("No tocar mai")) }; if let b = p.busy { return .no(b) }; let d = p.idleDays; return d < days ? .ask(d == 0 ? L("Hi has treballat avui") : d == 1 ? L("Hi has treballat ahir") : L("Hi has treballat fa \(d) dies")) : .ready }
    func ready(_ p: Project) -> [Item] { hold(p) == .ready ? items(p).filter { $0.gate == .ready } : [] }
    func possible(_ p: Project) -> [Item] { hold(p).allowed ? items(p).filter { $0.gate.allowed } : [] }
    func forPilot(_ p: Project) -> [Item] {
        if locked.contains(p.path) { return [] }; let i = items(p).filter { $0.gate == .ready && Pilot.wants($0, in: p) }; if p.isSpecial { return i }; guard visited.contains(p.path) else { return [] }
        let free = p.busy == nil && Agents.at(p.path, agents) == nil && Date().timeIntervalSince(p.touched) >= Double(quiet) * 60; return free ? i : i.filter { $0.kind == .worktree }
    }
    var pilotBytes: Int64 { projects.reduce(0) { $0 + forPilot($1).reduce(0) { $0 + $1.bytes } } }
    var pilotToday: Int64 { rounds.filter { $0.by == .pilot && !$0.memory && Calendar.current.isDateInToday($0.date) }.reduce(0) { $0 + $1.freed } }
    var pilotLast: Round? { rounds.last { $0.by == .pilot && !$0.undone } }
    var shown: [Project] { projects.filter { !items($0).isEmpty }.sorted { bytes($0) > bytes($1) } }
    var total: Int64 { projects.reduce(0) { $0 + bytes($1) } }
    var readyBytes: Int64 { projects.reduce(0) { $0 + ready($1).reduce(0) { $0 + $1.bytes } } }
    var readyCount: Int { projects.filter { !ready($0).isEmpty }.count }
    var stale: [Worker] { workers.filter(\.stale) }
    var idleMemory: UInt64 { workers.filter { $0.gate == .ready }.reduce(0) { $0 + $1.memory } }

    // ── Looking ──
    func look() {
        let f = processes; let r = roots, m = minutes, ag = agents, kept = locked, d = disk, measure = measuring && watched; var a = activity, mt = meter
        Task { see(await Task.detached(priority: .utility) { Health.read(d) }.value) }
        Task { let (w, b, h, hot, mt2) = await Task.detached(priority: .utility) { () -> ([Worker], Activity, [Agent], [Busy]?, Meter) in let ps = f(), live = Agents.live(ps); a.note(ps); let w = a.workers(ps, roots: r, minutes: m, agents: ag + live, kept: kept, turns: Turns.now()); var hot: [Busy]?
                if measure { let raws = Self.testing ? [] : Meter.read(); hot = mt.rates(raws).map { Meter.list(raws, $0, ps, workers: w, roots: r, agents: live) } }; return (w, a, live, hot, mt) }.value
            if measure, measuring { meter = mt2; if let hot, busy != hot { busy = hot } }
            // The full look at the disk can take minutes: agents do not wait for it
            if lastScan == nil || scanning, agents != h { agents = h }; if !looked { looked = true }
            activity = b; if workers != w { workers = w }; forcing = forcing.filter { i in w.contains { $0.root == i } }
            if autoProcs || pilot { for x in w where (x.gate == .ready || (pilot && x.stuck)) && (asked[x.root].map { Date().timeIntervalSince($0) > 600 } ?? true) { asked[x.root] = Date(); stop(x, by: pilot ? .pilot : .days) } } }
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
    private var disk: String { roots.first ?? NSHomeDirectory() }
    private func see(_ h: Health) { if health != h { health = h }; if free != h.diskFree { free = h.diskFree } }
    private func space() { let d = disk; Task { see(await Task.detached(priority: .utility) { Health.read(d) }.value) } }

    // ── Acting ──
    func cleanReady() { take(projects.compactMap { p in let i = ready(p); return i.isEmpty ? nil : (p, i) }, who: .hand) }
    func clean(_ p: Project) { take([(p, possible(p))], who: .hand) }
    func clean(_ p: Project, only: Set<String>) { take([(p, possible(p).filter { only.contains($0.path) })], who: .hand) }
    private func sweep() { take(projects.compactMap { p in let i = ready(p); return i.isEmpty ? nil : (p, i) }, who: .days(days)) }
    private func take(_ what: [(Project, [Item])], who: Who) {
        let jobs = what.flatMap { p, i in i.sorted { $0.path.count > $1.path.count }.map { (p, $0) } }; guard !Self.readOnly, !jobs.isEmpty, !working else { return }; working = true; let mine = roots, rs = roots + Self.extra, never = locked, ow = owners, q = Double(quiet) * 60, byHand = who.byHand, d = disk; message = nil
        Task {
            let r = await Task.detached(priority: .userInitiated) { () -> ([Held], [(String, String)], Health) in
                let before = Health.read(d); var ok: [Held] = [], no: [(String, String)] = []
                for (p, i) in jobs { guard !never.contains(p.path), let root = rs.first(where: { p.path.hasPrefix($0 + "/") }) else { continue }; do { ok.append(try Cleaner.take(i, project: p.path, root: root, who: who, owners: ow, roots: mine, quiet: q)) } catch { no.append((p.name, (error as? Refusal)?.why ?? "\(error)")) } }
                return (ok, no, before) }.value; working = false
            if !r.0.isEmpty {
                finish()                                              // an earlier batch no longer waits
                held = r.0; let gone = Set(r.0.map(\.original)); meal = (meal.id + 1, Set(r.0.map(\.project)), false)
                for k in projects.indices { projects[k].items.removeAll { i in gone.contains(i.path) || gone.contains { i.path.hasPrefix($0 + "/") } } }
                undoUntil = Date().addingTimeInterval(undoTime); let t = undoTime
                let round = Round(by: .init(who), parts: r.0.map { h in .init(path: h.original, project: Project(path: h.project, items: [], touched: .distantPast, busy: nil).name, label: h.item.kind.label, name: h.item.title ?? String(h.original.dropFirst(h.project.count + 1)), bytes: h.item.bytes, fate: .held, kind: h.item.kind) }, before: r.2); heldRound = round.id; rounds.append(round); save()
                purge = Task { try? await Task.sleep(nanoseconds: UInt64(t * 1e9)); if !Task.isCancelled { finish() } }
            }
            if let (f, why) = r.1.first, byHand || r.0.isEmpty && autoDisk { message = r.1.count == 1 ? L("No s'ha tocat \(f): \(why).") : L("No s'han tocat \(r.1.count) carpetes. \(f): \(why).") }
        }
    }
    private func save() { rounds = Diary.trim(rounds); diary.save(rounds) }
    private func settle(_ id: UUID?, _ after: Health? = nil, _ fate: (Round.Part) -> Round.Fate) { guard let k = rounds.firstIndex(where: { $0.id == id }) else { return }; rounds[k].settle(fate); if let after { rounds[k].after = after }; save() }
    var heldBytes: Int64 { held.reduce(0) { $0 + $1.item.bytes } }
    func undo() {
        guard !held.isEmpty, !working else { return }; working = true; purge?.cancel(); let h = held, id = heldRound; held = []; undoUntil = nil
        Task { let back = await Task.detached(priority: .userInitiated) { h.reversed().filter { Cleaner.putBack($0) } }.value; working = false      // the last one taken first: a worktree before what was inside it
            meal = (meal.id + 1, Set(back.map(\.project)), true); for x in back { if let k = projects.firstIndex(where: { $0.path == x.project }) { projects[k].items.append(x.item); projects[k].items.sort { $0.bytes > $1.bytes } } }
            let home = Set(back.map(\.original)); settle(id) { home.contains($0.path) ? .back : .gone }; let stuck = h.filter { x in !back.contains(x) }; if !stuck.isEmpty { message = stuck.count == 1 ? L("1 ja s'havia tornat a crear i es queda com està.") : L("\(stuck.count) ja s'havien tornat a crear i es queden com estan."); let s = stuck; Task.detached(priority: .utility) { s.forEach { _ = Cleaner.purge($0) } } }
            if pilot { pilot = false; message = L("He aturat el pilot automàtic perquè has desfet l'última neteja.") } else if autoDisk { autoDisk = false; message = L("He aturat la neteja automàtica perquè has desfet l'última.") } }
    }
    /// Really deletes what is being held.
    func finish() { purge?.cancel(); guard !held.isEmpty else { return }; let h = held, id = heldRound, d = disk; held = []; undoUntil = nil
        // The disk takes a moment to give the room back
        Task { let (bad, after) = await Task.detached(priority: .utility) { () -> (Set<String>, Health) in let bad = Set(h.filter { !Cleaner.purge($0) }.map(\.original)); try? await Task.sleep(nanoseconds: 700_000_000); return (bad, Health.read(d)) }.value
            if !bad.isEmpty { message = bad.count == 1 ? L("1 carpeta no s'ha pogut esborrar del tot.") : L("\(bad.count) carpetes no s'han pogut esborrar del tot.") }; settle(id, after) { bad.contains($0.path) ? .failed : .gone }; see(after) } }
    func finishNow() { purge?.cancel(); guard !held.isEmpty else { return }; let bad = Set(held.filter { !Cleaner.purge($0) }.map(\.original)); held = []; settle(heldRound, Health.read(disk)) { bad.contains($0.path) ? .failed : .gone } }

    func stop(_ w: Worker, by: Round.By = .hand) {
        guard !Self.readOnly, w.gate.allowed else { return }; let force = forcing.contains(w.root), d = disk, before = Health.read(d); guard Procs.terminate(w.root, force: force) else { look(); return }; for c in w.family { _ = Procs.terminate(c, force: force) }
        Task { try? await Task.sleep(nanoseconds: 3_000_000_000); if Procs.alive(w.root) { forcing.insert(w.root) } else { stopped(w, by, before, await Task.detached(priority: .utility) { Health.read(d) }.value) }; look() }
    }
    /// Several stopped together are told as one.
    private func stopped(_ w: Worker, _ by: Round.By, _ before: Health, _ after: Health) {
        let p = Round.Part(path: "", project: w.project ?? w.tool.label, label: w.tool.label, name: w.title, bytes: Int64(w.memory), fate: .gone, tool: w.tool); see(after)
        if let k = rounds.indices.last, rounds[k].memory, rounds[k].by == by, Date().timeIntervalSince(rounds[k].date) < 10 { rounds[k].parts.append(p); rounds[k].after = after } else { rounds.append(Round(by: by, memory: true, parts: [p], before: before, after: after)) }; save()
    }
    /// Opens the browser with its windows without stopping the headless one that is in its place.
    func open(_ app: String) {
        guard !Self.readOnly, !Self.testing, let u = ["/Applications/", NSHomeDirectory() + "/Applications/"].map({ URL(fileURLWithPath: $0 + app + ".app") }).first(where: { FileManager.default.fileExists(atPath: $0.path) }) else { return }
        let c = NSWorkspace.OpenConfiguration(); c.createsNewApplicationInstance = true; c.activates = true; NSWorkspace.shared.openApplication(at: u, configuration: c)
    }
    func stopIdle() { workers.filter { $0.gate == .ready }.forEach { stop($0) } }
}
func size(_ n: Int64) -> String { if n >= 1_000_000_000 { let g = Double(n) / 1e9; return gb(g, g >= 100 ? 0 : 1) }; return n.formatted(.byteCount(style: .file, allowedUnits: n >= 1_000_000 ? .mb : .kb, spellsOutZero: false).locale(tongue)) }
