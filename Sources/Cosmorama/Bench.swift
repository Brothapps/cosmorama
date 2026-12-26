import AppKit

/// `--selftest <folder> --bench`: how much processor and memory each situation takes. Windows stay beneath everything.
@MainActor enum Bench {
    struct Use { let cpu: Double, wall: Double, wakes: UInt64, mem: Double, peak: Double }
    private static let tick: Double = { var t = mach_timebase_info_data_t(); mach_timebase_info(&t); return Double(t.numer) / Double(t.denom) / 1e9 }()
    static func use() -> Use { var u = rusage_info_v4(); _ = withUnsafeMutablePointer(to: &u) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }; return Use(cpu: Double(u.ri_user_time + u.ri_system_time) * tick, wall: ProcessInfo.processInfo.systemUptime, wakes: u.ri_interrupt_wkups + u.ri_pkg_idle_wkups, mem: Double(u.ri_phys_footprint) / 1e6, peak: Double(u.ri_lifetime_max_phys_footprint) / 1e6) }
    static func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    static func say(_ s: String) { print(s); fflush(stdout) }
    static func report(_ n: String, _ a: Use, _ extra: String = "") { let b = use(), t = b.wall - a.wall; say(String(format: "%@ | %.2f %% CPU | %.0f MB | %.1f desp/s | %.2f s %@", n.padding(toLength: 34, withPad: " ", startingAt: 0), (b.cpu - a.cpu) / t * 100, b.mem, Double(b.wakes - a.wakes) / t, t, extra)) }
    static func rest(_ n: String, _ s: Double, _ extra: () -> String = { "" }) async { await wait(1); let a = use(); await wait(s); report(n, a, extra()) }
    static func end() { say(String(format: "pic de memòria %.0f MB", use().peak)); exit(0) }
    static func run(_ d: AppDelegate, _ dir: String) async {
        let m = d.model!, w = d.window!, s = d.scene!; func gpu(_ f: Int, _ t: Double, _ g: Double) -> String { let e = ProcessInfo.processInfo.systemUptime - t; return String(format: "| %.0f fps, GPU %.1f %%", Double(s.frames - f) / e, (SceneView.gpu - g) / e * 100) }
        precondition(Model.readOnly); let t = ProcessInfo.processInfo.systemUptime; let ps = await Task.detached { () -> Int in var n = 0; for _ in 0..<5 { n = Procs.all().count }; return n }.value; say(String(format: "llegir %d processos: %.0f ms", ps, (ProcessInfo.processInfo.systemUptime - t) * 200))
        for n in ["primera mirada a ~/apps", "segona, amb mides desades"] { let a = use(), k = m.sizes.measured; if n.hasPrefix("p") { m.add(NSHomeDirectory() + "/apps") } else { m.scan() }; await wait(0.2); var seen = -1.0; while m.scanning { if seen < 0 && !m.projects.isEmpty { seen = use().wall - a.wall }; await wait(0.1) }; if n.hasPrefix("p") { say(String(format: "primers planetes: %.1f s", seen)) }; report(n, a, String(format: "| CPU total %.1f s, %d carpetes mesurades", use().cpu - a.cpu, m.sizes.measured - k)) }
        await wait(3); for (n, k) in [("oberta, en repòs", 10.0)] { await wait(1); let a = use(), f = s.frames, g = SceneView.gpu; await wait(k); report(n, a, gpu(f, a.wall, g)) }
        do { let a = use(), f = s.frames, g = SceneView.gpu; s.preview(s.bodies.map(\.id)); await wait(2.4); report("forat negre engolint-ho tot", a, gpu(f, a.wall, g)) }
        await wait(1); let m0 = use().mem; for _ in 0..<60 { d.togglePanel(); await wait(0.03); d.closePanel(); await wait(0.01) }; let m1 = use().mem; for _ in 0..<40 { m.look(); await wait(0.15) }; await wait(1); say(String(format: "memòria: %.0f MB → 60 obertures de la barra %.0f MB → 40 lectures de processos %.0f MB", m0, m1, use().mem))
        w.performClose(nil); await wait(1); let f = s.frames, g = SceneView.gpu, a = use(); await wait(30); report("tancada, vigilant", a, gpu(f, a.wall, g)); do { m.pilot = true; await wait(2); while m.pulsing { await wait(0.1) }; let b = use(), n = m.sizes.measured; await wait(125); report("tancada, amb el pilot", b, "| \(m.agents.count) agents, \(m.sizes.measured - n) carpetes mesurades, trauria \(size(m.pilotBytes))"); m.pilot = false }; say("moguts o aturats: \(m.held.count + m.rounds.count)"); end()
    }
}
