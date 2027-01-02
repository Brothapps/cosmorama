import AppKit
import CWalk
import SwiftUI

let args = Array(CommandLine.arguments.dropFirst())
/// Self-tests stay beneath every other window and never take the keyboard.
let quiet = Model.testing
let under = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

/// The self-tests click on it, and a click would take the keyboard from the app somebody is typing in.
final class Panel: NSPanel { override var canBecomeKey: Bool { !quiet }; override func cancelOperation(_ s: Any?) { (NSApp.delegate as? AppDelegate)?.closePanel() } }
final class Host<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var model: Model!, scene: SceneView!, window: NSWindow!, panel: Panel!, item: NSStatusItem!, outside: Any?, tests: SelfTest?
    let back = Color(red: 0.065, green: 0.07, blue: 0.11)
    func applicationDidFinishLaunching(_ n: Notification) {
        let sup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Cosmorama")
        if quiet { let t = URL(fileURLWithPath: args.count > 1 ? args[1] : "/nonexistent"); Clones.root = real(t.path) + "/X"; if !args.contains("--bench") { Agents.home = real(t.path) + "/casa"; Scratch.folder = real(t.path) + "/claude/s"; Eas.root = real(t.path) + "/T" }; model = Model(store: UserDefaults(suiteName: SelfTest.suite)!, support: t.appendingPathComponent("support"), undoTime: 20); let mine = getpid(); if !args.contains("--bench") { model.processes = { let ps = Procs.all(); return ps.filter { $0.ppid == mine } } } }
        else { model = Model(store: .standard, support: sup) }
        scene = SceneView(model)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        Updates.shared.start(window)
        window.title = "Cosmorama"; window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden; window.isReleasedWhenClosed = false; window.minSize = NSSize(width: 900, height: 600); window.setFrameAutosaveName(quiet ? "" : "main"); window.backgroundColor = NSColor(back); window.delegate = self
        let h = Host(rootView: MainView(m: model, scene: scene, choose: { [weak self] in self?.choose() })); h.sizingOptions = []; h.safeAreaRegions = []; window.contentView = h; if quiet || !window.setFrameUsingName("main") { window.setContentSize(NSSize(width: 1180, height: 760)); window.center() }
        panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .popUpMenu; panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true; panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false; panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let ph = Host(rootView: BarView(m: model, back: back, window: { [weak self] in self?.closePanel(); self?.showWindow() }, close: { [weak self] in self?.closePanel() }, resized: { [weak self] in self?.place($0) })); ph.sizingOptions = [.intrinsicContentSize]; panel.contentView = ph
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength); item.button?.image = Self.icon(); item.button?.toolTip = "Cosmorama"; item.button?.setAccessibilityLabel("Cosmorama"); item.button?.target = self; item.button?.action = #selector(togglePanel); item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        menu()
        if quiet { window.level = under; window.collectionBehavior = [.stationary, .ignoresCycle]; window.orderBack(nil); if args.contains("--bench") { Task { await Bench.run(self, args[1]) } } else { tests = SelfTest(self, args); tests?.run() } } else if NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue != keyAELaunchedAsLogInItem { showWindow() } else { NSApp.setActivationPolicy(.accessory) }
    }
    func showWindow() { defer { watch() }; if quiet { window.orderBack(nil); return }; NSApp.setActivationPolicy(.regular); if window.isMiniaturized { window.deminiaturize(nil) }; window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    /// Without a window the app leaves the Dock and stays in the menu bar.
    private func leaveDock() { DispatchQueue.main.async { [weak self] in if let w = self?.window, !w.isVisible, !w.isMiniaturized { NSApp.setActivationPolicy(.accessory) } } }
    /// ⌘Q in the window asks first. With only the menu bar icon left, it quits straight away, like the button there.
    @objc func askQuit() {
        guard NSApp.modalWindow == nil else { return }; guard window.isVisible || window.isMiniaturized else { NSApp.terminate(nil); return }; closePanel()
        let a = NSAlert(); a.messageText = L("Vols sortir de Cosmorama?"); a.informativeText = L("Si només tanques la finestra, Cosmorama continua a la barra de menús."); a.addButton(withTitle: L("Surt de Cosmorama")); a.addButton(withTitle: L("Cancel·la")); NSApp.activate()
        if a.runModal() == .alertFirstButtonReturn { NSApp.terminate(nil) }
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows v: Bool) -> Bool { showWindow(); return true }

    @objc func togglePanel() {
        if panel.isVisible { closePanel(); return }
        panel.contentView?.layoutSubtreeIfNeeded(); place(panel.contentView?.fittingSize ?? .zero)
        defer { watch() }; if quiet { panel.level = under; panel.orderBack(nil); return }
        panel.makeKeyAndOrderFront(nil); item.button?.highlight(true)
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.closePanel() } }
    }
    func closePanel() { panel.orderOut(nil); watch(); item.button?.highlight(false); if let o = outside { NSEvent.removeMonitor(o); outside = nil } }
    private func place(_ s: CGSize) {
        guard s.width > 1, let b = item?.button, let w = b.window, let sc = (w.screen ?? NSScreen.main)?.visibleFrame else { return }
        let r = w.convertToScreen(b.convert(b.bounds, to: nil)); panel.setFrame(NSRect(x: min(sc.maxX - s.width - 8, max(sc.minX + 8, r.midX - s.width / 2)), y: min(r.minY, sc.maxY) - s.height - 6, width: s.width, height: s.height), display: true); panel.invalidateShadow()
    }
    /// A ringed planet.
    static func icon() -> NSImage {
        let i = NSImage(size: NSSize(width: 21, height: 18), flipped: false) { _ in
            func col(_ k: Int) -> NSColor { let c = Heat.ramp[k]; return NSColor(srgbRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1) }
            let t = NSAffineTransform(); t.translateX(by: 10.5, yBy: 9); t.rotate(byDegrees: 22); t.concat(); let ring = NSBezierPath(ovalIn: NSRect(x: -9.4, y: -3, width: 18.8, height: 6)); ring.lineWidth = 1.7; col(3).setStroke(); ring.stroke()
            NSGradient(starting: col(4), ending: col(5))!.draw(in: NSBezierPath(ovalIn: NSRect(x: -5.4, y: -5.4, width: 10.8, height: 10.8)), relativeCenterPosition: NSPoint(x: -0.4, y: 0.5))
            NSBezierPath(rect: NSRect(x: -12, y: -12, width: 24, height: 12)).addClip(); ring.stroke(); return true
        }
        i.isTemplate = false; return i
    }
    func applicationWillTerminate(_ n: Notification) { model.finishNow() }
    private func watch() { let w = window.isVisible && (quiet || window.occlusionState.contains(.visible)); model.watched = panel.isVisible || w; scene.isPaused = !w }
    func windowDidChangeOcclusionState(_ n: Notification) { watch() }
    func windowWillClose(_ n: Notification) { leaveDock(); DispatchQueue.main.async { [weak self] in self?.watch() } }
    @objc func choose() {
        if !window.isVisible { showWindow() }
        let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false; o.prompt = L("Tria"); o.message = L("Tria la carpeta on tens els projectes")
        o.beginSheetModal(for: window) { [weak self] r in if r == .OK, let u = o.url { MainActor.assumeIsolated { self?.model.add(u.path) } } }
    }
    @objc func scan() { model.scan() }
    private func menu() {
        let main = NSMenu(); func add(_ t: String, _ it: [NSMenuItem]) { let i = NSMenuItem(), s = NSMenu(title: t); it.forEach(s.addItem); i.submenu = s; main.addItem(i) }
        func mk(_ t: String, _ a: Selector, _ k: String, _ mine: Bool = false) -> NSMenuItem { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); if mine { i.target = self }; return i }
        add("Cosmorama", [Links.shared.aboutItem] + Updates.shared.items + [.separator(), mk(L("Amaga Cosmorama"), #selector(NSApplication.hide(_:)), "h"), mk(L("Surt de Cosmorama"), #selector(askQuit), "q", true)])
        add(L("Neteja"), [mk(L("Torna a mirar"), #selector(scan), "r", true), mk(L("Afegeix una carpeta de treball…"), #selector(choose), "o", true)])
        add(L("Idioma"), LanguageMenu.shared.items); add(L("Finestra"), [mk(L("Tanca"), #selector(NSWindow.performClose(_:)), "w"), mk(L("Minimitza"), #selector(NSWindow.performMiniaturize(_:)), "m")]); add(L("Ajuda"), Links.shared.items); NSApp.mainMenu = main
    }
}

struct BarView: View {
    @ObservedObject var m: Model; let back: Color, window: () -> Void, close: () -> Void, resized: (CGSize) -> Void
    var body: some View {
        VStack(spacing: 0) {
            BarSummary(m: m)
            LinksRow(done: close).padding(.horizontal, 18).padding(.bottom, 10)
            HStack { Button("Obre la finestra", action: window).spot("bar-window"); Spacer(); Button("Surt de Cosmorama") { NSApp.terminate(nil) } }.buttonStyle(.plain).font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.75)).padding(.horizontal, 18).padding(.bottom, 14)
        }.frame(width: 340).preferredColorScheme(.dark).background(back, in: RoundedRectangle(cornerRadius: 16, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.14)).allowsHitTesting(false)).onGeometryChange(for: CGSize.self) { $0.size } action: { resized($0) }
    }
}
if args.first == "--hidden" {        // the hidden files of the home folder and of the workspaces given, touching nothing: --hidden [--sizes] [workspace…]
    let roots = args.dropFirst().filter { $0 != "--sizes" }.map(real), t = Traces.read(roots), home = NSHomeDirectory(); var g = Ledger(); let ps = Procs.all()
    if args.contains("--sizes") { for h in HiddenFiles.list(home: home, roots: roots, [], t, g) where h.name != ".Trash" { let r = HiddenFiles.measure(h.path, parts: h.parts.map(\.path)); g.note(h.path, r.bytes); g.parts.merge(r.parts) { $1 } } }
    for h in HiddenFiles.list(home: home, roots: roots, ps, t, g) {
        print("\(h.verdict)  \(h.bytes.map(size) ?? "–")  \((h.path as NSString).abbreviatingWithTildeInPath)  [\(h.tag.rawValue)] \(h.tool ?? "")  \(h.why)"); if !h.users.isEmpty { print("      used by: \(h.users.joined(separator: ", "))") }; if !h.ties.isEmpty { print("      projects: \(h.ties.map { "\($0.project) (\($0.proof))" }.joined(separator: ", "))") }
        for p in h.parts { print("      \(p.verdict)  \(p.bytes.map(size) ?? "–")  \(p.name)  \(p.ties.map(\.project).joined(separator: ", "))") }
    }
    exit(0)
}
if args.first == "--report" {        // what would happen, touching nothing: --report <workspace>
    let root = args.count > 1 ? real(args[1]) : ""; if let no = Finder.refuse(root: root) { print(no); exit(1) }
    let ps = Procs.all(), ds = args.count > 2 ? Int(args[2]) ?? 14 : 14; var sum: Int64 = 0, big: Int64 = 0, go: Int64 = 0; let lock = NSLock(), list = Finder.projects(in: root); var lines: [(Int64, String)] = []
    DispatchQueue.concurrentPerform(iterations: list.count) { i in let p = list[i], l = Finder.look(p), busy = Procs.user(of: p, in: ps), idle = Int(Date().timeIntervalSince(l.touched) / 86_400); var t = "", own: Int64 = 0, app: Int64 = 0, ok: Int64 = 0
        for (path, k) in l.found { let s = cw_measure(path), g = Finder.gate(path, k, project: p, product: s.product); own += Int64(s.bytes); app += Int64(s.apparent); if g == .ready && busy == nil && idle >= ds { ok += Int64(s.bytes) }; t += "      \(size(Int64(s.bytes)))  \(path.dropFirst(p.count + 1))  \(g.why ?? "")\n" }
        lock.lock(); sum += own; big += app; go += ok; lines.append((own, "\(size(own)) propi, \(size(app)) aparent, \(size(ok)) ara  \((p as NSString).lastPathComponent)  fa \(idle) dies  \(busy ?? "")\n" + t)); lock.unlock() }
    for x in lines.sorted(by: { $0.0 > $1.0 }) { print(x.1, terminator: "") }
    for f in Clones.folders() { let p = Clones.project(f, ps); print(p.name); for i in p.items { print("      \(size(i.bytes)) propi, \(size(i.apparent)) aparent  \((i.path as NSString).lastPathComponent)  \(i.gate.why ?? "es pot treure")") } }
    let now = Now.read(ps, Owners(), [root]), sz = Sizes(URL(fileURLWithPath: "/dev/null")), seen = now.visited(); print("\nAGENTS"); for a in now.agents { print("  \(a.pid) \(a.busy ? "treballa" : "espera") \((a.cwd as NSString).lastPathComponent)  \(a.name)") }
    var fly: Int64 = 0; print("PILOT"); for p in [Scratch.project(now, sz, quiet: 3600, memo: .init()), Eas.project(now, sz, quiet: 3600)].compactMap({ $0 }) { print(p.name, size(p.bytes)); for i in p.items { if i.gate == .ready { fly += i.bytes }; print("  \(i.gate == .ready ? "SURT " : "queda") \(size(i.bytes))  \(i.title ?? "")  \(i.path.dropFirst(p.path.count + 1))  \(i.gate.why ?? "")") } }
    for p in list { for t in Trees.folders(p) { print("  worktree \(t.dropFirst(root.count + 1))  \(Trees.gate(t, project: p, quiet: 3600, now).why ?? "SURT")") }; let l = Finder.look(p), why = seen.contains(p) ? Pilot.free(p, touched: l.touched, quiet: 3600, now) : "cap agent hi ha treballat fa poc"
        for (x, k) in l.found where Pilot.builds.contains(k) || x.contains(Trees.mark) { let s = cw_measure(x), g = Finder.gate(x, k, project: p, product: s.product); if s.bytes < 1_000_000 { continue }; if why == nil && g == .ready { fly += Int64(s.bytes) }; print("  \(why == nil && g == .ready ? "SURT " : "queda") \(size(Int64(s.bytes)))  \(x.dropFirst(root.count + 1))  \(why ?? g.why ?? "")") } }
    print("El pilot trauria \(size(fly))\n")
    var a = Activity(); a.note(ps); for w in a.workers(ps, roots: [root], minutes: 60, turns: Turns.now()) { print("\(w.stale ? "OBSOLET" : "PROCÉS") \(w.title) pid \(w.root.pid) \(w.project ?? "-") \(size(Int64(w.memory)))  \(w.gate.why ?? "")") }
    print("TOTAL \(size(sum)) propi, \(size(big)) aparent; ara mateix sortirien \(size(go))"); exit(0)
}
if args.first == "--pulse", args.count > 1 { setvbuf(stdout, nil, _IONBF, 0)        // what the autopilot's minute costs, touching nothing
    let root = real(args[1]), ow = Owners(), sz = Sizes(URL(fileURLWithPath: "/dev/null")), memo = Scratch.Memo(); func cpu() -> Double { Double(clock()) / Double(CLOCKS_PER_SEC) }
    for k in 1...3 { var t = Date(), c = cpu(); let t0 = t, c0 = c; func lap(_ n: String) { print(String(format: "  %@ %.2f s, cpu %.2f s", n, Date().timeIntervalSince(t), cpu() - c)); t = Date(); c = cpu() }
        print("round \(k)"); let ps = Procs.all(); lap("processes"); let now = Now.read(ps, ow, [root]); lap("agents and logs"); _ = Scratch.project(now, sz, quiet: 3600, memo: memo, light: true); lap("sessions"); _ = Eas.project(now, sz, quiet: 3600, light: true); lap("eas")
        let v = now.visited().filter { Finder.isRealFolder($0) && Agents.at($0, now.agents) == nil }.prefix(k == 1 ? 0 : 2); for p in v { _ = Model.read(p, now, sz, 3600) }; lap("\(v.count) projects"); print(String(format: "  TOTAL %.2f s, cpu %.2f s", Date().timeIntervalSince(t0), cpu() - c0)) }; exit(0)
}
let app = NSApplication.shared; app.setActivationPolicy(quiet ? .accessory : .regular)
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate; app.run()
