import AppKit

/// Decides when an agent deserves a sound: it finished its turn, or it cannot go on without the person.
struct Bells {
    enum Mood { case working, background, idle, asks
        /// Claude Code writes 'busy', 'shell' (it waits for something it left running), 'idle' and 'waiting' (a permission or a question).
        init(_ status: String?, _ waitingFor: String?) { switch status { case "waiting": self = .asks; case "idle": self = waitingFor == nil ? .idle : .asks; case "shell": self = .background; default: self = waitingFor == nil ? .working : .asks } } }
    enum Ring: String, CaseIterable { case done, asks
        var label: String { self == .done ? L("Quan un agent acaba") : L("Quan un agent et necessita") }
        var note: String { self == .done ? L("Ha acabat el torn i espera el que li diguis.") : L("Demana un permís o et fa una pregunta.") }
        var usual: String { self == .done ? "Glass" : "Ping" } }
    static let sounds = ["Glass", "Ping", "Hero", "Pop", "Tink", "Purr", "Bottle", "Blow", "Submarine", "Funk", "Frog", "Morse", "Sosumi", "Basso"]
    private struct Seen { var mood: Mood, since: Date, worked: Bool, told: Bool }
    private var seen: [String: Seen] = [:]
    /// A state has to last two seconds: between two steps agents rest for an instant. What was already so on the first look makes no sound.
    mutating func hear(_ now: [String: Mood], at t: Date = Date()) -> Set<Ring> {
        var out: Set<Ring> = []; seen = seen.filter { now[$0.key] != nil }
        for (id, m) in now {
            guard var k = seen[id] else { seen[id] = Seen(mood: m, since: t, worked: m == .working || m == .background, told: true); continue }
            if k.mood != m { k.mood = m; k.since = t; k.told = false }; if m == .working { k.worked = true }
            if !k.told, t.timeIntervalSince(k.since) >= 2 { k.told = true; if m == .asks { out.insert(.asks); k.worked = false } else if m == .idle, k.worked { out.insert(.done); k.worked = false } }
            seen[id] = k
        }
        return out
    }
}

/// Looks at the cards of the open sessions every two seconds, only while some sound is on.
@MainActor final class Bell: ObservableObject {
    @Published var on: Set<String> { didSet { store.set(Array(on), forKey: "sounds"); pace() } }
    @Published private var chosen: [String: String] { didSet { store.set(chosen, forKey: "soundNames") } }
    private let store: UserDefaults; private var bells = Bells(), timer: Timer?, looking = false
    var play: (String) -> Void = { n in guard !Model.testing else { return }; let s = NSSound(named: n); s?.stop(); s?.play() }
    var changed: () -> Void = {}
    init(_ s: UserDefaults) { store = s; on = Set(s.stringArray(forKey: "sounds") ?? []); chosen = s.dictionary(forKey: "soundNames") as? [String: String] ?? [:]; pace() }
    func name(_ r: Bells.Ring) -> String { chosen[r.rawValue] ?? r.usual }
    func choose(_ r: Bells.Ring, _ n: String) { chosen[r.rawValue] = n; play(n) }
    func set(_ r: Bells.Ring, _ v: Bool) { if v { on.insert(r.rawValue); play(name(r)) } else { on.remove(r.rawValue) } }
    private func pace() {
        changed(); if on.isEmpty { timer?.invalidate(); timer = nil; bells = Bells(); return }; guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }; timer?.tolerance = 0.4; look()
    }
    private func look() {
        guard !looking else { return }; looking = true
        Task { let now = await Task.detached(priority: .utility) { Agents.moods() }.value; looking = false; guard !on.isEmpty else { return }
            let r = bells.hear(now).filter { on.contains($0.rawValue) }; if r.contains(.asks) { play(name(.asks)) } else if r.contains(.done) { play(name(.done)) } }
    }
}
