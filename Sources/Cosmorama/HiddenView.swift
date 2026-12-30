import SwiftUI

private let green = Color(red: 0.20, green: 0.76, blue: 0.44), amber = Color(red: 1, green: 0.72, blue: 0.20), red = Color(red: 1, green: 0.42, blue: 0.38), soft = Color.white.opacity(0.62)
private func lamp(_ v: Verdict) -> Color { switch v { case .free: green; case .keep: red; default: amber } }

/// The hidden files of the home folder and of the workspaces: what each one is, who uses it and whether it could go. Only to look at.
struct HiddenList: View {
    @ObservedObject var a: Attic; let m: Model; @State private var open: String?
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 2) {
            Text("Arxius ocults").font(.system(size: 14, weight: .bold)).padding(.horizontal, 8).padding(.top, 6)
            Text("Els que comencen amb un punt, a la teva carpeta d'usuari i a les de treball. Només per mirar: aquí no s'esborra res.").font(.system(size: 11.5)).foregroundStyle(soft).padding(.horizontal, 8).fixedSize(horizontal: false, vertical: true)
            if a.ledger.at != nil { Text("\(size(a.total)) en total. Es podrien eliminar \(size(a.freeable)).").font(.system(size: 13, weight: .semibold)).padding(.horizontal, 8).padding(.top, 6).fixedSize(horizontal: false, vertical: true) }
            if let x = a.measuring { HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Mesurant \(x.name)… \(Int(x.done * 100)) %").font(.system(size: 12)).foregroundStyle(soft).lineLimit(1) }.padding(8) }
            else if a.looked { Small(L("Torna a mesurar")) { a.measure(m.roots) }.spot("hidden-measure").padding(.horizontal, 8).padding(.vertical, 6) }
            if !a.looked { Loading(t: L("Buscant arxius ocults…")) }
            ForEach(a.items) { row($0) }
            if a.looked { Text("Les mides es mesuren un cop al dia i no compten el que es comparteix amb altres carpetes. Si no surt cap projecte, no vol dir que cap no el faci servir. De les claus només se'n mira el nom.").font(.system(size: 11.5)).foregroundStyle(soft).padding(8).fixedSize(horizontal: false, vertical: true) }
        }.frame(maxWidth: .infinity, alignment: .leading).onAppear { a.visible = true; a.look(m.roots, m.processes) }.onDisappear { a.visible = false }
    }
    private func place(_ h: Hidden) -> String { (h.path as NSString).deletingLastPathComponent == Agents.home ? "~/" + h.name : ((h.path as NSString).deletingLastPathComponent as NSString).lastPathComponent + "/" + h.name }
    private func when(_ d: Date?) -> String? { d.map { let n = max(0, Int(Date().timeIntervalSince($0) / 86_400)); return n == 0 ? L("Ha canviat avui") : n == 1 ? L("Ha canviat ahir") : L("Sense canvis fa \(n) dies") } }
    private func change(_ n: Int64?) -> String? { n.flatMap { abs($0) < 1_000_000 ? nil : $0 > 0 ? L("Ha crescut \(size($0)) en 30 dies") : L("S'ha reduït \(size(-$0)) en 30 dies") } }
    private func badge(_ v: Verdict) -> some View { Label(v.label, systemImage: v.icon).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(lamp(v)).fixedSize() }
    private func chip(_ t: String, _ i: String? = nil) -> some View { HStack(spacing: 4) { if let i { Image(systemName: i).font(.system(size: 9)) }; Text(t) }.font(.system(size: 11, weight: .medium)).padding(.horizontal, 7).frame(height: 19).background(.white.opacity(0.10), in: Capsule()).fixedSize() }
    private func note(_ t: String, _ c: Color = soft) -> some View { Text(t).font(.system(size: 11.5)).foregroundStyle(c).fixedSize(horizontal: false, vertical: true) }

    private func row(_ h: Hidden) -> some View {
        let on = open == h.id
        return VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.easeOut(duration: 0.18)) { open = on ? nil : h.id } } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack { Text(place(h)).font(.system(size: 13.5, weight: .semibold)).lineLimit(1).truncationMode(.middle); Spacer(); Text(h.bytes.map(size) ?? "–").font(.system(size: 13.5, weight: .semibold).monospacedDigit()) }
                    HStack(spacing: 5) { chip(h.tag.label, h.tag.icon); if let t = h.tool { chip(t) }; Spacer(minLength: 4); badge(h.verdict) }
                    note(h.why); if !h.users.isEmpty { note(L("En ús ara: \(h.users.prefix(3).joined(separator: ", "))"), amber) }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).spot("hidden-" + h.name)
            if on {
                ForEach(h.parts.filter { ($0.bytes ?? .max) >= 1_000_000 || h.parts.count < 6 }) { p in VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) { Image(systemName: p.verdict.icon).font(.system(size: 11)).foregroundStyle(lamp(p.verdict)).accessibilityLabel(p.verdict.label); Text(p.name).lineLimit(1).truncationMode(.middle); Spacer(); Text(p.bytes.map(size) ?? "–").monospacedDigit() }.font(.system(size: 12))
                    note(p.why).padding(.leading, 20); if !p.ties.isEmpty { note(L("Projectes: \(p.ties.map(\.project).joined(separator: ", "))")).padding(.leading, 20) } }.padding(.vertical, 2) }
                if h.users.count > 3 { note(L("Processos: \(h.users.joined(separator: ", "))")) }
                note(h.ties.isEmpty ? L("Projectes: no se sap") : L("Projectes: \(h.ties.map { "\($0.project) (\($0.proof))" }.joined(separator: ", "))"))
                if let w = when(h.touched) { note(w) }; if let c = change(h.grown) { note(c) }
                Small(L("Mostra-ho al Finder")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: h.path)]) }
            }
        }.padding(.horizontal, 9).padding(.vertical, 8).background(.white.opacity(on ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}
