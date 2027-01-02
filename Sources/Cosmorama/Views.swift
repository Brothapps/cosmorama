import ServiceManagement
import SwiftUI

@MainActor enum Spots { static var at: [String: CGRect] = [:] }
extension View { func spot(_ n: String) -> some View { onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { Spots.at[n] = $0 } } }
private let green = Color(red: 0.20, green: 0.76, blue: 0.44), amber = Color(red: 1, green: 0.72, blue: 0.20), soft = Color.white.opacity(0.62)

struct Big: View {
    let t, i: String, c: Color, a: () -> Void; @State private var h = false; @Environment(\.isEnabled) private var on
    init(_ t: String, _ i: String, _ c: Color, _ a: @escaping () -> Void) { self.t = t; self.i = i; self.c = c; self.a = a }
    var body: some View { Button(action: a) { HStack(spacing: 8) { Image(systemName: i).font(.system(size: 13, weight: .semibold)); Text(t).font(.system(size: 14.5, weight: .semibold)).lineLimit(1) }.foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 1, y: 0.5).frame(maxWidth: .infinity).frame(height: 42).background(c.opacity(h ? 1 : 0.88), in: RoundedRectangle(cornerRadius: 11, style: .continuous)).contentShape(Rectangle()) }.buttonStyle(.plain).opacity(on ? 1 : 0.4).onHover { h = $0 } }
}
struct Small: View { let t: String, a: () -> Void; init(_ t: String, _ a: @escaping () -> Void) { self.t = t; self.a = a }
    var body: some View { Button(action: a) { Text(t).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 11).frame(height: 26).background(.white.opacity(0.14), in: Capsule()).contentShape(Rectangle()) }.buttonStyle(.plain) } }

/// Press once to see what it will do, again to do it.
struct CleanButton: View {
    @ObservedObject var m: Model; var prefix = ""; @State private var sure = false
    var body: some View {
        if m.working { HStack(spacing: 9) { ProgressView().controlSize(.small); Text("Comprovant i movent…").font(.system(size: 14, weight: .semibold)) }.frame(maxWidth: .infinity).frame(height: 42) }
        else if !m.held.isEmpty {
            HStack(spacing: 10) { VStack(alignment: .leading, spacing: 1) { Text("\(size(m.heldBytes)) fora").font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8); if let u = m.undoUntil { HStack(spacing: 3) { Text("S'esborra en"); Text(timerInterval: Date()...max(Date(), u), countsDown: true).monospacedDigit() }.font(.system(size: 11.5)).foregroundStyle(soft) } }; Spacer(); Small(L("Desfés")) { m.undo() }.spot(prefix + "undo"); Small(L("Esborra ja")) { m.finish() }.spot(prefix + "finish") }.padding(.horizontal, 12).frame(height: 48).background(green.opacity(0.22), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        } else if sure {
            HStack(spacing: 8) { Big(L("Sí, allibera \(size(m.readyBytes))"), "checkmark", Color(red: 0.93, green: 0.30, blue: 0.24)) { sure = false; m.cleanReady() }.spot(prefix + "sure"); Small(L("No")) { sure = false }.spot(prefix + "no") }
        } else { Big(m.readyBytes > 0 ? L("Allibera \(size(m.readyBytes))") : L("Res per alliberar ara"), "sparkles", green) { sure = true }.disabled(m.readyBytes == 0).spot(prefix + "clean") }
    }
}

/// Watches the agents and cleans up after them.
struct PilotCard: View {
    @ObservedObject var m: Model; var prefix = "", history: (() -> Void)? = nil
    private var line: String {
        let n = m.agents.count, who = n == 0 ? L("Cap agent obert ara.") : n == 1 ? L("Vigila 1 agent.") : L("Vigila \(n) agents.")
        if m.pilot { return sentences(who, m.pilotToday > 0 ? L("Avui ha alliberat \(size(m.pilotToday)).") : L("Ho mira cada minut."), last) }
        return m.pilotBytes > 0 ? L("Cada minut neteja el que deixen els agents. Ara trauria \(size(m.pilotBytes)).") : L("Cada minut neteja el que deixen els agents.")
    }
    private var last: String { guard let r = m.pilotLast else { return "" }; let t = r.date.formatted((Calendar.current.isDateInToday(r.date) ? Date.FormatStyle.dateTime : .dateTime.day().month()).hour().minute().locale(tongue)); return r.memory ? L("Última neteja: \(t), \(ram(r.bytes)) de RAM.") : L("Última neteja: \(t), \(size(r.waiting ? r.bytes : r.freed)).") }
    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: "paperplane.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).frame(width: 34, height: 34).background((m.pilot ? green : Color.white.opacity(0.14)), in: Circle()).symbolEffect(.pulse, options: .repeating, isActive: m.pulsing && m.pilot)
            VStack(alignment: .leading, spacing: 1) { Text("Pilot automàtic").font(.system(size: 14, weight: .semibold)); Text(line).font(.system(size: 11.5)).foregroundStyle(soft).fixedSize(horizontal: false, vertical: true); if let history, m.pilotLast != nil { Button("Mira l'historial", action: history).buttonStyle(.plain).font(.system(size: 11.5, weight: .semibold)).underline().spot("to-history") } }
            Spacer(minLength: 4); Toggle("Pilot automàtic", isOn: $m.pilot).labelsHidden().toggleStyle(.switch).tint(green).spot(prefix + "pilot")
        }.padding(.horizontal, 11).padding(.vertical, 9).background(m.pilot ? green.opacity(0.16) : .white.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

struct MainView: View {
    @ObservedObject var m: Model; let scene: SceneView, choose: () -> Void; @State private var tab = 0
    var body: some View {
        HStack(spacing: 0) {
            SceneBox(view: scene).overlay(alignment: .bottom) { if !m.roots.isEmpty { Text("Més gran i més vermell = més espai per recuperar. Apagat = no es toca ara.").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.6)).padding(.bottom, 10).allowsHitTesting(false) } }.spot("scene")
            VStack(spacing: 0) { Group { if m.roots.isEmpty { welcome } else { side } }.frame(maxHeight: .infinity); Divider().overlay(.white.opacity(0.12)); Gauges(m: m).padding(.horizontal, 20).padding(.top, 11).padding(.bottom, 14).spot("gauges") }.frame(width: 380).frame(maxHeight: .infinity).background(Color(red: 0.055, green: 0.058, blue: 0.095))
        }.preferredColorScheme(.dark)
    }
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer(); Text("On tens els projectes?").font(.system(size: 26, weight: .bold)); Text("Cosmorama hi busca el que les eines deixen enrere i es pot tornar a generar: node_modules, Pods, compilacions… Res no s'esborra fins que tu ho dius.").font(.system(size: 13.5)).foregroundStyle(soft).fixedSize(horizontal: false, vertical: true)
            ForEach(Model.suggestions.prefix(4), id: \.self) { p in Big((p as NSString).abbreviatingWithTildeInPath, "folder.fill", Color(red: 0.24, green: 0.45, blue: 0.95)) { m.add(p) } }
            Big(L("Tria una altra carpeta…"), "plus", .white.opacity(0.16), choose).spot("choose"); if let s = m.message { Text(s).font(.system(size: 12.5)).foregroundStyle(amber) }; Spacer()
        }.padding(26)
    }
    private var side: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(size(m.total)).font(.system(size: 40, weight: .bold).monospacedDigit()).contentTransition(.numericText())
                Text(m.scanning ? L("Mirant els projectes… \(Int(m.progress * 100)) %") : L("en coses que es poden tornar a generar")).font(.system(size: 13)).foregroundStyle(soft)
                Text(m.readyCount == 0 ? L("Cap projecte fa \(m.days) dies que no es toca.") : m.readyCount == 1 ? L("\(size(m.readyBytes)) en 1 projecte que fa \(m.days) dies o més que no toques.") : L("\(size(m.readyBytes)) en \(m.readyCount) projectes que fa \(m.days) dies o més que no toques.")).font(.system(size: 13)).foregroundStyle(soft).padding(.bottom, 12)
                CleanButton(m: m); PilotCard(m: m, history: { tab = 3 }).padding(.top, 8); if let s = m.message { Text(s).font(.system(size: 12)).foregroundStyle(amber).fixedSize(horizontal: false, vertical: true).padding(.top, 8) }
            }.padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 14)
            HStack(spacing: 4) { ForEach([(0, L("Projectes")), (1, L("Agents")), (4, L("Ocults")), (3, L("Historial")), (2, L("Regles"))], id: \.0) { i, t in Button { tab = i } label: { Text(i == 1 && m.idleMemory > 0 ? "\(t) •" : t).font(.system(size: 13, weight: .semibold)).foregroundStyle(tab == i ? .white : soft).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity).frame(height: 30).background(tab == i ? Color.white.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous)).contentShape(Rectangle()) }.buttonStyle(.plain).spot("tab\(i)") } }.padding(3).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous)).padding(.horizontal, 18).padding(.bottom, 8)
            ScrollViewReader { r in ScrollView { Group { if tab == 0 { list } else if tab == 1 { Processes(m: m) } else if tab == 3 { History(m: m) } else if tab == 4 { HiddenList(a: m.attic, m: m) } else { Rules(m: m, choose: choose) } }.padding(.horizontal, 12).padding(.bottom, 16) }.onChange(of: m.selected) { _, s in if let s { tab = 0; withAnimation { r.scrollTo(s, anchor: .center) } } } }
        }
    }
    private var list: some View { let l = m.shown, top = l.first.map(m.bytes) ?? 1; return LazyVStack(spacing: 2) { ForEach(l) { Row(m: m, p: $0, top: top).id($0.path) } } }
}

struct Row: View {
    @ObservedObject var m: Model; let p: Project, top: Int64; @State private var sure = false; @State private var picked: Set<String> = []; @State private var hover = false
    var body: some View {
        let b = m.bytes(p), h = m.hold(p), open = m.selected == p.path, ready = !m.ready(p).isEmpty
        VStack(alignment: .leading, spacing: 6) {
            Button { sure = false; picked = []; withAnimation(.easeOut(duration: 0.18)) { m.selected = open ? nil : p.path } } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) { Text(p.name).font(.system(size: 13.5, weight: .semibold)).lineLimit(1); if case .no = h { Image(systemName: m.locked.contains(p.path) ? "lock.fill" : "bolt.fill").font(.system(size: 9.5)).foregroundStyle(soft) }; Spacer(); Text(size(b)).font(.system(size: 13.5, weight: .semibold).monospacedDigit()) }
                    GeometryReader { g in Capsule().fill(Heat.color(b)).frame(width: max(4, g.size.width * CGFloat(Double(b) / Double(max(1, top))))) }.frame(height: 5).opacity(ready ? 1 : 0.38)
                    Text(h.why ?? (p.isClones ? L("Còpies que el navegador deixa en tancar-se malament") : p.path == Scratch.folder ? L("Carpetes temporals que cada sessió deixa enrere") : p.path == Eas.folder ? L("Còpies temporals dels builds locals") : L("Fa \(p.idleDays) dies que no el toques"))).font(.system(size: 11.5)).foregroundStyle(soft).lineLimit(1)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).spot("row-" + p.name)
            if open {
                let all = m.items(p), can = m.possible(p), free = Set(can.map(\.path)), mine = can.filter { picked.contains($0.path) }
                if can.count > 1 { Button { sure = false; picked = mine.count == can.count ? [] : free } label: { HStack(spacing: 8) { box(mine.count == can.count, mine.isEmpty ? "square" : "minus.square.fill"); Text("Tria-ho tot").font(.system(size: 12, weight: .semibold)); Spacer() }.frame(height: 24).contentShape(Rectangle()) }.buttonStyle(.plain).spot("rowall-" + p.name) }
                ForEach(all.prefix(60)) { i in let ok = free.contains(i.path)
                    Button { sure = false; if picked.contains(i.path) { picked.remove(i.path) } else { picked.insert(i.path) } } label: { line(i, ok) }.buttonStyle(.plain).disabled(!ok).spot("item-" + i.path)
                }
                if all.count > 60 { Text(all.count == 61 ? L("I 1 més petita.") : L("I \(all.count - 60) més petites.")).font(.system(size: 11)).foregroundStyle(soft) }
                HStack(spacing: 8) {
                    if !can.isEmpty { if sure && !mine.isEmpty { Small(L("Sí, allibera \(size(mine.reduce(0) { $0 + $1.bytes }))")) { sure = false; m.clean(p, only: Set(mine.map(\.path))); picked = [] }.spot("rowsure-" + p.name); Small(L("No")) { sure = false } } else if mine.isEmpty { Text("Tria què vols alliberar").font(.system(size: 12)).foregroundStyle(soft).frame(height: 26) } else { Small(L("Allibera \(size(mine.reduce(0) { $0 + $1.bytes }))")) { sure = true }.spot("rowclean-" + p.name) } }
                    Spacer(); Small(m.locked.contains(p.path) ? L("Permet tocar-lo") : L("No tocar mai")) { if m.locked.contains(p.path) { m.locked.remove(p.path) } else { m.locked.insert(p.path) } }.spot("lock-" + p.name) }.padding(.top, 3)
            }
        }.padding(.horizontal, 9).padding(.vertical, 8).background(.white.opacity(open ? 0.09 : hover ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous)).onHover { hover = $0 }
    }
    private func box(_ on: Bool, _ off: String = "square") -> some View { Image(systemName: on ? "checkmark.square.fill" : off).font(.system(size: 15)).foregroundStyle(on || off != "square" ? green : soft).frame(width: 18) }
    private func line(_ i: Item, _ ok: Bool) -> some View {
        let shared = i.apparent > i.bytes * 2 && i.apparent > 50_000_000 && i.kind != .scratch && i.kind != .worktree, note = i.gate.why ?? (shared ? L("Sembla que ocupi \(size(i.apparent)), però ho comparteix") : i.kind.remake)
        return HStack(alignment: .top, spacing: 8) { if ok { box(picked.contains(i.path)) } else { Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(soft.opacity(0.6)).frame(width: 18, height: 18) }
            VStack(alignment: .leading, spacing: 1) { HStack { Text(i.title ?? (p.isClones ? (i.path as NSString).lastPathComponent : String(i.path.dropFirst(p.path.count + 1)))).lineLimit(1).truncationMode(i.title == nil ? .head : .tail); Spacer(); Text(size(i.bytes)).monospacedDigit() }.font(.system(size: 12)); Text(note).font(.system(size: 11)).foregroundStyle(i.gate == .ready ? soft : amber).lineLimit(1) }
        }.padding(.vertical, 3).contentShape(Rectangle())
    }
}

/// A sound when an agent finishes or needs the person.
struct Sounds: View {
    @ObservedObject var b: Bell
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Avisa'm amb un so").font(.system(size: 14, weight: .bold)).padding(.top, 10)
            ForEach(Bells.Ring.allCases, id: \.self) { r in let on = b.on.contains(r.rawValue)
                HStack(spacing: 8) { VStack(alignment: .leading, spacing: 1) { Text(r.label).font(.system(size: 13, weight: .medium)); Text(r.note).font(.system(size: 11.5)).foregroundStyle(soft).fixedSize(horizontal: false, vertical: true) }; Spacer(minLength: 4)
                    if on { Picker("So", selection: Binding { b.name(r) } set: { b.choose(r, $0) }) { ForEach(Bells.sounds, id: \.self) { Text($0).tag($0) } }.labelsHidden().controlSize(.small).fixedSize() }
                    Toggle(r.label, isOn: Binding { on } set: { b.set(r, $0) }).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(green).spot("sound-" + r.rawValue) } }
            if !b.on.isEmpty { Text("Només amb Claude Code, i mentre Cosmorama és obert, encara que sigui sense finestra.").font(.system(size: 11.5)).foregroundStyle(soft).fixedSize(horizontal: false, vertical: true) }
        }.padding(.horizontal, 8)
    }
}

struct Loading: View { let t: String
    var body: some View { HStack(spacing: 11) { ProgressView().controlSize(.small).frame(width: 30, height: 30); VStack(alignment: .leading, spacing: 1) { Text(t).font(.system(size: 13, weight: .semibold)); Text("Pot trigar una estona si el Mac va molt carregat.").font(.system(size: 11.5)).foregroundStyle(soft) }; Spacer(minLength: 0) }.padding(.horizontal, 8).padding(.vertical, 5) } }

struct Processes: View {
    @ObservedObject var m: Model
    private func state(_ a: Agent) -> String { let p = Agents.project(a.cwd, m.roots).map { ($0 as NSString).lastPathComponent } ?? (a.cwd as NSString).abbreviatingWithTildeInPath; return a.asks ? L("\(p), et necessita") : a.busy ? L("\(p), treballant") : L("\(p), esperant") }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Agents").font(.system(size: 14, weight: .bold)).padding(.horizontal, 8).padding(.top, 6)
            if !m.looked { Loading(t: L("Buscant els agents oberts…")) } else if m.agents.isEmpty { Text("Cap agent obert.").font(.system(size: 13)).foregroundStyle(soft).padding(8) }
            ForEach(m.agents) { a in HStack(spacing: 10) {
                Image(systemName: a.codex ? "chevron.left.forwardslash.chevron.right" : "sparkle").font(.system(size: 13, weight: .semibold)).frame(width: 30, height: 30).background((a.asks ? amber : a.busy ? green : Color.white.opacity(0.14)).gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 1) { Text(a.name).font(.system(size: 13, weight: .semibold)).lineLimit(1); Text(state(a)).font(.system(size: 11.5)).foregroundStyle(soft).lineLimit(1) }; Spacer(minLength: 0) }.padding(.horizontal, 8).padding(.vertical, 5) }
            Text("Gasten CPU ara").font(.system(size: 14, weight: .bold)).padding(.horizontal, 8).padding(.top, 10)
            Text("Només per mirar: aquí no s'atura res. L'etiqueta diu si seria perillós aturar-ho. Un 100 % és un nucli sencer.").font(.system(size: 11.5)).foregroundStyle(soft).padding(.horizontal, 8).fixedSize(horizontal: false, vertical: true)
            if let l = m.busy { if l.isEmpty { Text("Ara mateix res no gasta gaire CPU.").font(.system(size: 13)).foregroundStyle(soft).padding(8) }; ForEach(l) { hot($0) } } else { Loading(t: L("Mesurant la CPU…")) }
            Sounds(b: m.bell)
            Text("Processos").font(.system(size: 14, weight: .bold)).padding(.horizontal, 8).padding(.top, 10)
            if !m.looked { Loading(t: L("Buscant processos en marxa…")) } else if m.workers.allSatisfy(\.stale) { Text("Cap Metro, servidor, Gradle, Kotlin ni Watchman en marxa.").font(.system(size: 13)).foregroundStyle(soft).padding(8) }
            ForEach(m.workers.filter { !$0.stale }) { row($0) }
            if !m.stale.isEmpty {
                Text("Obsolets").font(.system(size: 14, weight: .bold)).padding(.horizontal, 8).padding(.top, 10)
                Text("Ja no tenen qui els va obrir: el que un agent va deixar fa més d'un dia, gasta CPU sense parar o impedeix obrir el teu navegador, i els emuladors i les proves d'Xcode de fa més de dues hores. El pilot només atura els navegadors sense finestra encallats. La resta, només tu.").font(.system(size: 11.5)).foregroundStyle(soft).padding(.horizontal, 8).fixedSize(horizontal: false, vertical: true)
                ForEach(m.stale) { row($0) }
            }
            Text("El temps es compta mentre Cosmorama és obert. Res que treballi o que tingui algú connectat no s'atura sol, tret d'un navegador sense finestra encallat que ningú no fa servir.").font(.system(size: 11.5)).foregroundStyle(soft).padding(8).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading).onAppear { m.measuring = true }.onDisappear { m.measuring = false }
    }
    private func hot(_ b: Busy) -> some View {
        let c = b.risk == .safe ? green : b.risk == .care ? amber : Color(red: 1, green: 0.42, blue: 0.38)
        let facts = [L("\(Int((b.cpu * 100).rounded())) % de CPU"), b.memory > 0 ? size(Int64(b.memory)) : nil, b.count > 1 ? L("\(b.count) processos") : nil, b.owner.map { L("de \($0)") }].compactMap { $0 }.joined(separator: " · ")
        return HStack(spacing: 10) {
            Image(systemName: b.icon).font(.system(size: 13, weight: .semibold)).frame(width: 30, height: 30).background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) { Text(b.name + (b.project.map { " · \($0)" } ?? "")).font(.system(size: 13, weight: .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true); Text(facts).font(.system(size: 11.5).monospacedDigit()).lineLimit(2).fixedSize(horizontal: false, vertical: true); Text(b.why).font(.system(size: 11.5)).foregroundStyle(soft).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 4); Label(b.risk.label, systemImage: b.risk.icon).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(c).fixedSize()
        }.padding(8).accessibilityElement(children: .combine)
    }
    private func why(_ w: Worker) -> String { let s = w.gate.why ?? L("Oblidat fa \(Int(w.idle / 60)) min"), c = Int((w.cpu * 100).rounded()); return c >= 5 ? L("\(s), \(c) % de CPU") : s }
    private func row(_ w: Worker) -> some View {
        HStack(spacing: 10) {
            Image(systemName: w.tool.icon).font(.system(size: 13, weight: .semibold)).frame(width: 30, height: 30).background(Heat.color(Int64(w.memory) * 4).gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) { Text(w.title + (w.project.map { " · \($0)" } ?? "")).font(.system(size: 13, weight: .semibold)).lineLimit(1); Text(sentences(L("\(size(Int64(w.memory))) de memòria."), why(w))).font(.system(size: 11.5)).foregroundStyle(soft).lineLimit(2) }
            Spacer(); if let a = w.blocks { Small(L("Obre \(a)")) { m.open(a) }.spot("open-\(w.root.pid)") }; if w.gate.allowed { Small(m.forcing.contains(w.root) ? L("Força") : L("Atura")) { m.stop(w) }.spot("stop-\(w.root.pid)") } }.padding(8)
    }
}

struct Rules: View {
    @ObservedObject var m: Model; let choose: () -> Void; @State private var login = SMAppService.mainApp.status == .enabled; @State private var loginError: String?
    private func head(_ t: String) -> some View { Text(t).font(.system(size: 14, weight: .bold)).padding(.top, 14).padding(.bottom, 2) }
    private func toggle(_ t: String, _ s: String, _ b: Binding<Bool>, _ n: String) -> some View { HStack { VStack(alignment: .leading, spacing: 1) { Text(t).font(.system(size: 13, weight: .medium)); Text(s).font(.system(size: 11.5)).foregroundStyle(soft).fixedSize(horizontal: false, vertical: true) }; Spacer(); Toggle(t, isOn: b).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(green).spot(n) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            head(L("Pilot automàtic")); Text("Cada minut treu el que els agents han deixat: carpetes de sessions tancades, worktrees sense res pendent, builds d'EAS abandonats i compilacions. També atura els processos oblidats i els navegadors sense finestra encallats. No toca mai una sessió oberta ni els node_modules dels projectes.").font(.system(size: 11.5)).foregroundStyle(soft).fixedSize(horizontal: false, vertical: true)
            HStack { Text("Espera des de l'últim canvi").font(.system(size: 13)); Spacer(); Picker("Espera", selection: $m.quiet) { ForEach([15, 60, 180, 720, 1440], id: \.self) { Text($0 < 60 ? L("\($0) min") : L("\($0 / 60) h")).tag($0) } }.labelsHidden().fixedSize() }
            head(L("Neteja sola"))
            toggle(L("Allibera espai"), m.readyBytes > 0 ? L("Si l'actives, ara trauria \(size(m.readyBytes)). Després, ho mira cada mitja hora.") : L("Ho mira cada mitja hora mentre l'app és oberta."), $m.autoDisk, "autoDisk"); toggle(L("Atura processos oblidats"), L("Metro, servidors, Gradle, Kotlin i Watchman en repòs, i ordres de consulta penjades."), $m.autoProcs, "autoProcs")
            toggle(L("Obre en iniciar la sessió"), loginError ?? L("Només la icona de la barra, sense finestra."), Binding { login } set: { on in do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; loginError = nil } catch { loginError = L("No s'ha pogut canviar: \(error.localizedDescription)") }; login = SMAppService.mainApp.status == .enabled }, "login")
            HStack { Text("Projectes sense tocar des de fa").font(.system(size: 13)); Spacer(); Picker("Dies", selection: $m.days) { ForEach([3, 7, 14, 30, 60], id: \.self) { Text("\($0) dies").tag($0) } }.labelsHidden().fixedSize() }
            HStack { Text("Processos en repòs des de fa").font(.system(size: 13)); Spacer(); Picker("Minuts", selection: $m.minutes) { ForEach([15, 30, 60, 120, 240], id: \.self) { Text($0 < 60 ? L("\($0) min") : L("\($0 / 60) h")).tag($0) } }.labelsHidden().fixedSize() }
            head(L("Carpetes de treball"))
            ForEach(m.roots, id: \.self) { r in HStack { Image(systemName: "folder.fill").foregroundStyle(Color(red: 0.4, green: 0.6, blue: 1)); Text((r as NSString).abbreviatingWithTildeInPath).font(.system(size: 13)).lineLimit(1).truncationMode(.middle); Spacer(); Small(L("Treu")) { m.remove(r) } } }
            Small(L("Afegeix una carpeta…"), choose)
            head(L("Què pot netejar"))
            ForEach(Junk.allCases) { k in toggle(k.label, k.remake, Binding { !m.off.contains(k) } set: { if $0 { m.off.remove(k) } else { m.off.insert(k) } }, "kind-\(k.rawValue)") }
        }.padding(.horizontal, 8)
    }
}

struct BarSummary: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) { Text(size(m.total)).font(.system(size: 30, weight: .bold).monospacedDigit()); Text("per recuperar").font(.system(size: 13)).foregroundStyle(soft); Spacer() }; Gauges(m: m)
            let l = Array(m.shown.prefix(5)), top = l.first.map(m.bytes) ?? 1
            ForEach(l) { p in HStack(spacing: 8) { Text(p.name).font(.system(size: 12.5)).lineLimit(1).frame(width: 122, alignment: .leading); GeometryReader { g in Capsule().fill(Heat.color(m.bytes(p))).frame(width: max(4, g.size.width * CGFloat(Double(m.bytes(p)) / Double(max(1, top)))), height: 7).frame(maxHeight: .infinity) }.opacity(m.ready(p).isEmpty ? 0.38 : 1); Text(size(m.bytes(p))).font(.system(size: 12).monospacedDigit()).foregroundStyle(soft).frame(width: 62, alignment: .trailing) }.frame(height: 16) }
            if !m.roots.isEmpty { CleanButton(m: m, prefix: "bar-") }
            if let s = m.message { Text(s).font(.system(size: 12)).foregroundStyle(amber).fixedSize(horizontal: false, vertical: true) }
            let idle = m.workers.filter { $0.gate == .ready }
            HStack { VStack(alignment: .leading, spacing: 1) { Text(idle.isEmpty ? L("Cap procés oblidat") : idle.count == 1 ? L("1 procés oblidat") : L("\(idle.count) processos oblidats")).font(.system(size: 13, weight: .medium)); Text(idle.isEmpty ? L("\(m.workers.count - m.stale.count) en marxa") : L("\(size(Int64(m.idleMemory))) de memòria")).font(.system(size: 11.5)).foregroundStyle(soft) }; Spacer(); if !idle.isEmpty { Small(L("Atura'ls")) { m.stopIdle() } } }
            if !m.stale.isEmpty { Text(m.stale.count == 1 ? L("1 procés obsolet, a la pestanya Agents") : L("\(m.stale.count) processos obsolets, a la pestanya Agents")).font(.system(size: 11.5)).foregroundStyle(amber) }
            PilotCard(m: m, prefix: "bar-")
        }.padding(18)
    }
}
