import SwiftUI

private let green = Color(red: 0.20, green: 0.76, blue: 0.44), amber = Color(red: 1, green: 0.72, blue: 0.20), soft = Color.white.opacity(0.62)

/// The disk and the memory of the Mac right now. Always in sight.
struct Gauges: View {
    @ObservedObject var m: Model
    var body: some View {
        let h = m.health
        VStack(alignment: .leading, spacing: 6) {
            gauge(L("Disc"), h.map { L("\(room($0.diskFree)) lliures de \(size($0.diskTotal))") }, h.map { 1 - Double($0.diskFree) / Double(max(1, $0.diskTotal)) })
            gauge(L("Memòria RAM"), h.map(\.memory), h.map { Double($0.ramUsed) / Double(max(1, $0.ramTotal)) })
        }
    }
    private func gauge(_ t: String, _ s: String?, _ v: Double?) -> some View { let f = min(1, max(0, v ?? 0)); return VStack(alignment: .leading, spacing: 4) { HStack { Text(t).font(.system(size: 12.5, weight: .semibold)); Spacer(); Text(s ?? "…").font(.system(size: 12).monospacedDigit()).foregroundStyle(soft) }
        GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(.white.opacity(0.10)); Capsule().fill(f > 0.9 ? amber : green).frame(width: v == nil ? 0 : max(4, g.size.width * f)) } }.frame(height: 5) } }
}

struct History: View {
    @ObservedObject var m: Model
    private func since(_ days: Int) -> Int64 { let from = Calendar.current.date(byAdding: .day, value: -days, to: Calendar.current.startOfDay(for: Date()))!; return m.rounds.reduce(0) { $0 + ($1.by == .pilot && !$1.memory && $1.date >= from ? $1.freed : 0) } }
    private func day(_ d: Date) -> String { let c = Calendar.current; return c.isDateInToday(d) ? L("Avui") : c.isDateInYesterday(d) ? L("Ahir") : d.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(tongue)) }
    var body: some View {
        let l = Array(m.rounds.suffix(200).reversed())
        LazyVStack(alignment: .leading, spacing: 6) {
            Text("Què ha alliberat el pilot").font(.system(size: 14, weight: .bold)).padding(.top, 6)
            HStack(spacing: 0) { total(L("Avui"), since(0)); total(L("7 dies"), since(6)); total(L("30 dies"), since(29)) }
            if l.isEmpty { Text("Encara no s'ha netejat res. Cada neteja sortirà aquí, amb què ha tret i com ha quedat el Mac.").font(.system(size: 12.5)).foregroundStyle(soft).fixedSize(horizontal: false, vertical: true).padding(.top, 12) }
            ForEach(Array(l.enumerated()), id: \.element.id) { i, r in
                if i == 0 || !Calendar.current.isDate(l[i - 1].date, inSameDayAs: r.date) { Text(day(r.date)).font(.system(size: 14, weight: .bold)).padding(.top, 12) }
                RoundRow(r: r, until: r.waiting ? m.undoUntil : nil, last: i == 0)
            }
            if !l.isEmpty { Text("El disc i la memòria són els de tot el Mac: també hi compta el que fan els altres programes. L'historial es guarda 90 dies i no surt d'aquest Mac.").font(.system(size: 11.5)).foregroundStyle(soft).fixedSize(horizontal: false, vertical: true).padding(.top, 8) }
        }.padding(.horizontal, 8).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func total(_ t: String, _ n: Int64) -> some View { VStack(alignment: .leading, spacing: 1) { Text(n == 0 ? "0" : size(n)).font(.system(size: 17, weight: .bold).monospacedDigit()); Text(t).font(.system(size: 11.5)).foregroundStyle(soft) }.frame(maxWidth: .infinity, alignment: .leading) }
}

/// One clean-up. The state of the Mac is always in sight; the list of what went opens with a click.
struct RoundRow: View {
    let r: Round, until: Date?, last: Bool; @State private var open = false; @State private var hover = false
    private var what: String { let p = r.projects, two = p.prefix(2).joined(separator: ", "); return p.count > 2 ? L("\(two) i \(p.count - 2) més") : two }
    private func detail(_ p: Round.Part) -> String { let t = p.label == p.name ? p.place : "\(p.place), \(p.what)"; return p.fate == .failed ? L("\(t). No s'ha pogut esborrar del tot") : p.fate == .back && !r.undone ? L("\(t). Recuperat") : t }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.easeOut(duration: 0.18)) { open.toggle() } } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) { Image(systemName: r.by.icon).font(.system(size: 11, weight: .semibold)).frame(width: 24, height: 24).background(r.by == .pilot && !r.undone ? green : .white.opacity(0.14), in: Circle())
                        VStack(alignment: .leading, spacing: 1) { Text(what).font(.system(size: 13, weight: .semibold)).lineLimit(1); Text(r.by.at(r.date.formatted(.dateTime.hour().minute().locale(tongue)))).font(.system(size: 11.5)).foregroundStyle(soft) }
                        Spacer(minLength: 4); Text(r.memory ? ram(r.bytes) + " RAM" : size(r.undone || r.waiting ? r.bytes : r.freed)).font(.system(size: 13.5, weight: .semibold).monospacedDigit()).strikethrough(r.undone).foregroundStyle(r.undone ? soft : .white); Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .bold)).foregroundStyle(soft).rotationEffect(.degrees(open ? 90 : 0)) }
                    report.padding(.leading, 32)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).spot(last ? "round-last" : "round-\(r.id)")
            if open { VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(r.parts.sorted { $0.bytes > $1.bytes }.prefix(80).enumerated()), id: \.offset) { _, p in HStack(alignment: .top) { VStack(alignment: .leading, spacing: 1) { Text(p.title).font(.system(size: 12)).lineLimit(1).truncationMode(.middle); Text(detail(p)).font(.system(size: 11)).foregroundStyle(p.fate == .failed ? amber : soft).lineLimit(1) }; Spacer(); Text(r.memory ? ram(p.bytes) : size(p.bytes)).font(.system(size: 12).monospacedDigit()) }.help(p.path) }
                if r.parts.count > 80 { Text(r.parts.count == 81 ? L("I 1 més petita.") : L("I \(r.parts.count - 80) més petites.")).font(.system(size: 11)).foregroundStyle(soft) }
            }.padding(.leading, 32).padding(.top, 2) }
        }.padding(.horizontal, 9).padding(.vertical, 8).background(.white.opacity(open ? 0.09 : hover ? 0.07 : 0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous)).onHover { hover = $0 }
    }
    @ViewBuilder private var report: some View {
        if r.waiting { if let u = until, u > Date() { HStack(spacing: 3) { Text("Encara es pot desfer. S'esborra en"); Text(timerInterval: Date()...u, countsDown: true).monospacedDigit() }.font(.system(size: 11.5)).foregroundStyle(soft) } else { Text("Esborrant…").font(.system(size: 11.5)).foregroundStyle(soft) } }
        else if r.undone { Text("Desfet: tot ha tornat al seu lloc.").font(.system(size: 11.5)).foregroundStyle(soft) }
        else { VStack(alignment: .leading, spacing: 2) {
            if r.memory { Text(r.parts.count == 1 ? L("Procés aturat") : L("\(r.parts.count) processos aturats")).font(.system(size: 11.5)).foregroundStyle(soft) }
            if let a = r.after { row(L("Disc:"), L("\(room(a.diskFree)) lliures"), r.before.map { room($0.diskFree) }); row(L("RAM:"), a.memory, r.before.map { ram($0.ramUsed) }); if open { row(L("Memòria al disc (swap):"), ram(a.swap), r.before.map { ram($0.swap) }) } }
            else { Text("Sense lectura de com va quedar el Mac.").font(.system(size: 11.5)).foregroundStyle(soft) } } }
    }
    private func row(_ t: String, _ now: String, _ was: String?) -> some View { (Text(t + " ").foregroundStyle(soft) + Text(now) + Text(was.map { " " + L("(abans \($0))") } ?? "").foregroundStyle(soft)).font(.system(size: 11.5).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.85) }
}
