import Foundation

/// The whole Mac at one moment: room on the disk and memory in use.
struct Health: Codable, Equatable {
    var diskFree: Int64 = 0, diskTotal: Int64 = 0, ramUsed: Int64 = 0, ramTotal: Int64 = 0, swap: Int64 = 0, pressure = 1
    var memory: String { let u = ram(ramUsed), t = ram(ramTotal); return pressure >= 4 ? L("\(u) de \(t), pressió molt alta") : pressure >= 2 ? L("\(u) de \(t), pressió alta") : L("\(u) de \(t), pressió normal") }
    private static let host = mach_host_self()
    static func read(_ path: String) -> Health {
        var h = Health(); if let v = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) { h.diskFree = v.volumeAvailableCapacityForImportantUsage ?? 0; h.diskTotal = Int64(v.volumeTotalCapacity ?? 0) }
        // The same sum as "Memory used" in Activity Monitor: apps, wired and compressed
        var s = vm_statistics64_data_t(), n = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &s) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(host, HOST_VM_INFO64, $0, &n) } }
        if ok == KERN_SUCCESS { h.ramUsed = (Int64(s.internal_page_count) - Int64(s.purgeable_count) + Int64(s.wire_count) + Int64(s.compressor_page_count)) * Int64(vm_kernel_page_size) }
        h.ramTotal = Int64(ProcessInfo.processInfo.physicalMemory)
        var w = xsw_usage(), z = MemoryLayout<xsw_usage>.size; if sysctlbyname("vm.swapusage", &w, &z, nil, 0) == 0 { h.swap = Int64(w.xsu_used) }
        var p: Int32 = 1; z = 4; if sysctlbyname("kern.memorystatus_vm_pressure_level", &p, &z, nil, 0) == 0 { h.pressure = Int(p) }
        return h
    }
}

/// One clean-up: who did it, what went, and how the Mac was before and after.
struct Round: Codable, Identifiable, Equatable {
    enum By: String, Codable { case hand, days, pilot
        init(_ w: Who) { switch w { case .hand: self = .hand; case .days: self = .days; case .pilot: self = .pilot } }
        func at(_ time: String) -> String { switch self { case .hand: L("\(time), a mà"); case .days: L("\(time), neteja sola"); case .pilot: L("\(time), pilot automàtic") } }
        var icon: String { switch self { case .hand: "hand.tap.fill"; case .days: "clock.fill"; case .pilot: "paperplane.fill" } } }
    /// `held` can still be undone; `failed` could not be deleted completely.
    enum Fate: String, Codable { case held, gone, back, failed }
    /// The texts are saved as they were that day. `kind` and `tool` let them be told in today's language; the first lines did not have them, and were always in Catalan.
    struct Part: Codable, Equatable { let path, project, label, name: String, bytes: Int64; var fate: Fate; var kind: Junk? = nil, tool: Tool? = nil
        private static func known(_ s: String) -> String { Bundle.main.localizedString(forKey: s, value: s, table: nil) }
        var what: String { kind?.label ?? tool?.label ?? Self.known(label) }
        var title: String { name == label ? what : name }
        var place: String { project == label ? what : Project.special(path) ?? (path.isEmpty && ["Sessions de Claude", "Builds d'EAS"].contains(project) ? Self.known(project) : project) }
    }
    var id = UUID(); var date = Date(); let by: By; var memory = false; var parts: [Part]; var before: Health?, after: Health?
    var bytes: Int64 { parts.reduce(0) { $0 + $1.bytes } }
    var freed: Int64 { parts.reduce(0) { $0 + ($1.fate == .gone ? $1.bytes : 0) } }
    var waiting: Bool { parts.contains { $0.fate == .held } }
    var undone: Bool { !waiting && !parts.contains { $0.fate == .gone || $0.fate == .failed } }
    var projects: [String] { parts.reduce(into: []) { if !$0.contains($1.place) { $0.append($1.place) } } }
    mutating func settle(_ fate: (Part) -> Fate) { for k in parts.indices where parts[k].fate == .held { parts[k].fate = fate(parts[k]) } }
}

/// Kept on this Mac only: ninety days, and never more than two thousand clean-ups.
struct Diary {
    private let file: URL; init(_ support: URL) { file = support.appendingPathComponent("neteges.json"); old = support.appendingPathComponent("historial.json") }; private let old: URL
    /// `byPilot`: the old lines did not say which automatic cleaning it was; if the slow one was never switched on, it was the pilot.
    func load(byPilot: Bool = false) -> [Round] {
        if let d = try? Data(contentsOf: file) {
            guard var r = try? JSONDecoder().decode([Round].self, from: d) else { try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("malmes")); return [] }
            // Whatever was waiting when the app closed is deleted on opening
            for k in r.indices { r[k].settle { _ in .gone } }; return r }
        // Before 'neteges.json' there was one line per folder
        let lines = (try? JSONDecoder().decode([Record].self, from: Data(contentsOf: old))) ?? []; var out: [Round] = []
        for l in lines { let p = Round.Part(path: "", project: l.project, label: l.kind.label, name: l.kind.label, bytes: l.bytes, fate: .gone, kind: l.kind), by: Round.By = !l.auto ? .hand : byPilot ? .pilot : .days
            if let k = out.indices.last, out[k].by == by, l.date.timeIntervalSince(out[k].date) < 1 { out[k].parts.append(p) } else { out.append(Round(date: l.date, by: by, parts: [p])) } }
        return out
    }
    static func trim(_ r: [Round]) -> [Round] { Array(r.filter { $0.date > Date().addingTimeInterval(-90 * 86_400) }.suffix(2000)) }
    func save(_ r: [Round]) { try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true); try? JSONEncoder().encode(r).write(to: file, options: .atomic) }
}
/// With a decimal always, so that small changes show.
func room(_ n: Int64) -> String { gb(Double(n) / 1e9, 1) }
/// Memory is counted in 1024s, as macOS does: a 32 GB Mac says 32.
func ram(_ n: Int64) -> String { let g = Double(n) / 1_073_741_824; return g >= 1 ? gb(g, (g * 10).rounded().truncatingRemainder(dividingBy: 10) == 0 ? 0 : 1) : L("\(n / 1_048_576) MB") }
