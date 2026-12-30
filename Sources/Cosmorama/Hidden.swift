import CWalk
import Foundation

/// What a hidden file or folder is for.
enum Tag: String, Codable { case cache, keys, config, data, tool, leftover, unknown
    var label: String { switch self { case .cache: L("Memòria cau"); case .keys: L("Claus"); case .config: L("Configuració"); case .data: L("Dades"); case .tool: L("Eina"); case .leftover: L("Resta"); case .unknown: L("Desconegut") } }
    var icon: String { switch self { case .cache: "arrow.triangle.2.circlepath"; case .keys: "key.fill"; case .config: "gearshape.fill"; case .data: "cylinder.fill"; case .tool: "hammer.fill"; case .leftover: "leaf.fill"; case .unknown: "questionmark" } }
}
/// May a person delete it? Only something the catalogue knows can be `free`.
enum Verdict: Int { case free, later, partly, review, keep
    var label: String { switch self { case .free: L("Es pot eliminar"); case .later: L("Ara no"); case .partly: L("En part"); case .review: L("Revisa-ho"); case .keep: L("No tocar") } }
    var icon: String { switch self { case .free: "checkmark.circle.fill"; case .later: "lock.fill"; case .partly: "circle.lefthalf.filled"; case .review: "exclamationmark.triangle.fill"; case .keep: "xmark.octagon.fill" } }
}
/// A project that uses it, and how that is known.
struct Tie: Equatable { let project, proof: String }
struct HiddenPart: Identifiable, Equatable { let path: String, name: String, verdict: Verdict, why: String; var bytes: Int64?, ties: [Tie] = []; var id: String { path } }
/// Something whose name starts with a dot, in the home folder or beside the projects. Only to look at: nothing here can delete it.
struct Hidden: Identifiable, Equatable {
    let path: String, name: String, tag: Tag, verdict: Verdict, why: String
    var tool: String?, bytes: Int64?, grown: Int64?, touched: Date?, users: [String] = [], ties: [Tie] = [], parts: [HiddenPart] = []
    var id: String { path }
    var freeable: Int64 { verdict == .free ? bytes ?? 0 : verdict == .partly ? parts.reduce(0) { $0 + ($1.verdict == .free ? $1.bytes ?? 0 : 0) } : 0 }
}

/// What is known about each name. A folder that is not here is never said to be deletable.
enum Catalog {
    /// `parts`: what is inside, as paths that may end in `*`. The first that matches decides.
    struct Rule { let tag: Tag, verdict: Verdict, why: String; var tool: String? = nil, parts: [(String, Verdict, String)] = [] }
    private static var again: String { L("Es torna a baixar quan fa falta") }
    private static var rebuilt: String { L("Es refà en compilar") }
    private static func keys(_ t: String? = nil) -> Rule { Rule(tag: .keys, verdict: .keep, why: L("Hi ha claus o sessions obertes"), tool: t) }
    private static func config(_ t: String? = nil) -> Rule { Rule(tag: .config, verdict: .keep, why: L("És configuració teva"), tool: t) }
    /// A folder that mixes what can be fetched again with what cannot.
    private static func mixed(_ t: String, _ parts: [(String, Verdict, String)]) -> Rule { Rule(tag: .cache, verdict: .partly, why: L("Només les parts en verd: la resta es queda"), tool: t, parts: parts) }
    private static func versions(_ t: String) -> Rule { Rule(tag: .tool, verdict: .review, why: L("Hi ha versions instal·lades que pots fer servir"), tool: t) }
    private static func old(_ t: String? = nil) -> Rule { Rule(tag: .leftover, verdict: .free, why: L("És una resta que no fa falta"), tool: t) }

    static let atHome: [String: Rule] = {
        var r: [String: Rule] = [
            ".gradle": mixed("Android", [("caches/*", .free, rebuilt), ("wrapper/dists/*", .free, again), ("jdks", .free, again), ("daemon", .free, L("Són registres"))]),
            ".npm": mixed("npm", [("_cacache", .free, again), ("_npx", .free, again), ("_logs", .free, L("Són registres")), ("_prebuilds", .free, again)]),
            ".bun": mixed("Bun", [("install/cache", .free, again)]),
            ".yarn": mixed("Yarn", [("berry/cache", .free, again), ("berry/metadata", .free, again), ("cache", .free, again)]),
            ".pnpm-store": Rule(tag: .cache, verdict: .free, why: again, tool: "pnpm"),
            ".expo": mixed("Expo", [("expo-go", .free, again), ("ios-simulator-app-cache", .free, again), ("android-apk-cache", .free, again), ("versions-cache", .free, again), ("native-modules-cache", .free, again), ("template-cache", .free, again), ("schema-cache", .free, again)]),
            ".cocoapods": mixed("CocoaPods", [("repos/trunk", .free, again)]),
            ".swiftpm": mixed("Swift", [("cache", .free, again)]),
            ".cargo": mixed("Rust", [("registry", .free, again), ("git", .free, again)]),
            ".pub-cache": mixed("Dart", [("hosted", .free, again)]),
            ".bundle": mixed("Ruby", [("cache", .free, again)]),
            ".nuget": mixed(".NET", [("packages", .free, again)]),
            ".android": Rule(tag: .tool, verdict: .review, why: L("Hi ha emuladors i la clau de proves"), tool: "Android", parts: [("avd/*.avd", .review, L("Un emulador: perdries el que hi tens instal·lat. Treu-lo des d'Android Studio")), ("cache", .review, again)]),
            ".cache": Rule(tag: .cache, verdict: .review, why: L("Cada eina hi desa el que pot tornar a baixar, però pot trigar"), parts: [("*", .review, again)]),
            ".m2": Rule(tag: .cache, verdict: .review, why: L("Es torna a baixar, tret del que hagis publicat només aquí"), tool: "Maven"),
            ".ollama": Rule(tag: .data, verdict: .review, why: L("Són models d'IA: es tornen a baixar, però ocupen molt"), tool: "Ollama", parts: [("models", .review, again)]),
            ".lmstudio": Rule(tag: .data, verdict: .review, why: L("Són models d'IA: es tornen a baixar, però ocupen molt"), tool: "LM Studio"),
            ".local": Rule(tag: .tool, verdict: .review, why: L("Hi ha programes instal·lats"), parts: [("share/*", .review, L("Dades d'un programa: mira si encara el fas servir"))]),
            ".claude": Rule(tag: .data, verdict: .keep, why: L("Hi ha les converses, la memòria i la configuració"), tool: "Claude Code"), ".codex": Rule(tag: .data, verdict: .keep, why: L("Hi ha les converses, la memòria i la configuració"), tool: "Codex"),
            ".gemini": Rule(tag: .data, verdict: .keep, why: L("Hi ha les converses, la memòria i la configuració"), tool: "Gemini"), ".copilot": Rule(tag: .data, verdict: .keep, why: L("Hi ha les converses, la memòria i la configuració"), tool: "Copilot"),
            ".Trash": Rule(tag: .data, verdict: .review, why: L("És la Paperera: buida-la des del Finder")),
            ".docker": config("Docker"), ".agents": config(), ".config": keys(), ".CFUserTextEncoding": config("macOS"), ".cups": config("macOS"),
            ".flipper": Rule(tag: .leftover, verdict: .review, why: L("Una eina que ja no es manté"), tool: "Flipper"),
            ".matplotlib": Rule(tag: .cache, verdict: .free, why: rebuilt2, tool: "Matplotlib"), ".node-gyp": Rule(tag: .cache, verdict: .free, why: again, tool: "Node"), ".thumbnails": Rule(tag: .cache, verdict: .free, why: rebuilt2),
            ".oracle_jre_usage": old("Java"), ".hawtjni": old("Java"), ".omnisharp": old(".NET"), ".DS_Store": Rule(tag: .leftover, verdict: .free, why: L("El Finder el torna a crear"), tool: "Finder")]
        for (n, t) in [(".ssh", "SSH"), (".gnupg", "GPG"), (".aws", "AWS"), (".azure", "Azure"), (".kube", "Kubernetes"), (".appstoreconnect", "Apple"), (".app-store", "Apple"), (".fastlane", "fastlane"), (".stripe", "Stripe"), (".supabase", "Supabase"), (".npmrc", "npm"), (".pypirc", "Python"), (".git-credentials", "Git"), (".emulator_console_auth_token", "Android")] { r[n] = keys(t) }
        for n in [".netrc", ".password-store", ".gh.json"] { r[n] = keys() }
        for n in [".zshrc", ".zprofile", ".zshenv", ".zlogin", ".bashrc", ".bash_profile", ".profile", ".inputrc", ".oh-my-zsh", ".vimrc", ".vim", ".tmux.conf", ".editorconfig", ".yarnrc", ".yarnrc.yml", ".condarc"] { r[n] = config() }
        for n in [".gitconfig", ".gitignore_global", ".gitignore"] { r[n] = config("Git") }; r[".claude.json"] = config("Claude Code")
        for (n, t) in [(".nvm", "Node"), (".fnm", "Node"), (".volta", "Node"), (".rbenv", "Ruby"), (".rvm", "Ruby"), (".gem", "Ruby"), (".pyenv", "Python"), (".rustup", "Rust"), (".sdkman", "Java"), (".asdf", "asdf"), (".deno", "Deno")] { r[n] = versions(t) }
        for (n, t) in [(".vscode", "VS Code"), (".cursor", "Cursor"), (".windsurf", "Windsurf")] { r[n] = Rule(tag: .tool, verdict: .review, why: L("Hi ha les extensions: treu-les des de l'editor"), tool: t) }
        for n in [".bash_history", ".zsh_history", ".bash_sessions", ".zsh_sessions", ".lesshst", ".node_repl_history", ".python_history", ".psql_history", ".viminfo"] { r[n] = Rule(tag: .data, verdict: .review, why: L("És l'historial del que has escrit: no es pot recuperar")) }
        for (n, t) in [(".n8n", "n8n"), (".mongodb", "MongoDB"), (".duckdb", "DuckDB"), (".streamlit", "Streamlit")] { r[n] = Rule(tag: .data, verdict: .review, why: L("Hi pot haver dades teves"), tool: t) }
        return r
    }()
    private static var rebuilt2: String { L("Es refà en arrencar") }
    /// Beside the projects the same name can be something else, so only these are known.
    static let atRoot: [String: Rule] = [".DS_Store": Rule(tag: .leftover, verdict: .free, why: L("El Finder el torna a crear"), tool: "Finder"), ".git": Rule(tag: .data, verdict: .keep, why: L("Hi ha tota la història del projecte"), tool: "Git"), ".gitignore": config("Git"),
        ".claude": config("Claude Code"), ".vscode": config("VS Code"), ".idea": config("JetBrains"), ".editorconfig": config(), ".npmrc": keys("npm")]

    static func secret(_ n: String) -> Bool { let l = n.lowercased(); return [".p8", ".p12", ".pem", ".pfx", ".key", ".jks", ".keystore", ".mobileprovision"].contains(where: l.hasSuffix) || l == ".env" || (l.hasPrefix(".env.") && !l.hasSuffix(".example")) || l.hasPrefix("id_rsa") || l.hasPrefix("id_ed25519") || l.hasPrefix("credentials") || (l.contains("service-account") && l.hasSuffix(".json")) }
    /// `inside`: the names it holds. Only names are looked at, never what is written in a file.
    static func rule(_ name: String, home: Bool, inside: [String]) -> Rule {
        let known = (home ? atHome : atRoot)[name]
        if known == nil || known?.verdict == .free, secret(name) || inside.contains(where: secret) { return Rule(tag: .keys, verdict: .keep, why: L("Pels noms, hi ha claus o credencials"), tool: known?.tool) }
        if let known { return known }; let l = name.lowercased()
        if l.hasPrefix(".zcompdump") { return Rule(tag: .cache, verdict: .free, why: rebuilt2) }
        if [".backup", ".bak", ".old", "~"].contains(where: l.hasSuffix) || l.contains(".bak") || l.contains(".backup") { return Rule(tag: .leftover, verdict: .review, why: L("Sembla una còpia antiga")) }
        return Rule(tag: .unknown, verdict: .review, why: L("No se sap de què és: mira-ho abans"))
    }
}

/// What the projects say about the tools they use: the files that only one tool writes, and the links they keep.
struct Traces: Equatable {
    /// Folder in the home folder (or a path inside it) → who uses it
    var ties: [String: [Tie]] = [:]
    /// Where the links of the projects lead
    var links: [(to: String, tie: Tie)] = []
    static func == (a: Traces, b: Traces) -> Bool { a.ties == b.ties && a.links.map(\.to) == b.links.map(\.to) && a.links.map(\.tie) == b.links.map(\.tie) }
    private static let marks: [String: String] = ["package-lock.json": ".npm", "yarn.lock": ".yarn", "bun.lock": ".bun", "bun.lockb": ".bun", "pnpm-lock.yaml": ".pnpm-store", "Podfile": ".cocoapods", "Package.swift": ".swiftpm", "Cargo.toml": ".cargo", "pubspec.yaml": ".pub-cache", "Gemfile": ".bundle", "eas.json": ".expo", "pom.xml": ".m2"]

    static func read(_ roots: [String]) -> Traces {
        var t = Traces()
        func add(_ k: String, _ x: Tie) { if t.ties[k]?.contains(where: { $0.project == x.project }) != true { t.ties[k, default: []].append(x) } }
        for r in roots { for p in Finder.projects(in: r) {
            let project = (p as NSString).lastPathComponent
            func walk(_ dir: String, _ depth: Int) {
                guard depth < 6, let d = opendir(dir) else { return }; var subs: [String] = []
                while let e = readdir(d) {
                    let n = withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: 1024) { String(cString: $0) } }, q = dir + "/" + n
                    if n == "." || n == ".." { continue }
                    if e.pointee.d_type == DT_LNK { let to = real(q); if to != q { t.links.append((to, Tie(project: project, proof: n))) } }
                    else if e.pointee.d_type == DT_DIR { if !n.hasPrefix("."), !Junk.names.contains(n) { subs.append(q) } }
                    else if n == "gradle-wrapper.properties" { add(".gradle", Tie(project: project, proof: n)); if let v = version(q) { add(".gradle/caches/" + v, Tie(project: project, proof: n)); add(".gradle/wrapper/dists/gradle-" + v, Tie(project: project, proof: n)) } }
                    else if let k = marks[n] { add(k, Tie(project: project, proof: n)) }
                }
                closedir(d); for s in subs { walk(s, depth + 1) }
            }
            walk(p, 0)
        } }
        return t
    }
    /// «8.14.1», from the address of the Gradle it downloads.
    private static func version(_ f: String) -> String? {
        guard let s = try? String(contentsOfFile: f, encoding: .utf8), let r = s.range(of: "gradle-[0-9][0-9a-z.-]*-(bin|all)[.]zip", options: .regularExpression) else { return nil }
        return String(s[r].dropFirst(7).dropLast(8))
    }
    func of(_ path: String, home: String) -> [Tie] {
        var out: [Tie] = []; func add(_ x: Tie) { if !out.contains(where: { $0.project == x.project }) { out.append(x) } }
        if path.hasPrefix(home + "/") { let k = String(path.dropFirst(home.count + 1)); (ties[k] ?? []).forEach(add); if k.hasPrefix(".gradle/wrapper/dists/") { for e in ["-bin", "-all"] where k.hasSuffix(e) { (ties[String(k.dropLast(4))] ?? []).forEach(add) } } }
        for l in links where l.to == path || l.to.hasPrefix(path + "/") { add(l.tie) }; return out.sorted { $0.project < $1.project }
    }
}

/// Sizes seen each day, so that growth can be told. Kept 90 days, only in this Mac.
struct Ledger: Codable, Equatable {
    struct Day: Codable, Equatable { let at: Date, bytes: Int64 }
    var days: [String: [Day]] = [:], parts: [String: Int64] = [:], at: Date?
    mutating func note(_ path: String, _ bytes: Int64, now: Date = Date()) {
        var l = (days[path] ?? []).filter { now.timeIntervalSince($0.at) < 90 * 86_400 }; if let x = l.last, Calendar.current.isDate(x.at, inSameDayAs: now) { l.removeLast() }; l.append(Day(at: now, bytes: bytes)); days[path] = l
    }
    /// Since the first look of the last 30 days. Nil until there are two days to compare.
    func grown(_ path: String) -> Int64? { guard let l = days[path], let z = l.last, let a = l.first(where: { z.at.timeIntervalSince($0.at) <= 30 * 86_400 }), a != z else { return nil }; return z.bytes - a.bytes }
    /// Forgets what is no longer there.
    mutating func trim(_ alive: Set<String>) { days = days.filter { alive.contains($0.key) }; parts = parts.filter { p in alive.contains { p.key.hasPrefix($0 + "/") } } }
}

enum HiddenFiles {
    static func names(_ d: String) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: d)) ?? [] }
    /// The parts of a rule that exist, each one with what the rule says.
    static func parts(_ path: String, _ r: Catalog.Rule) -> [HiddenPart] {
        var out: [HiddenPart] = []
        for (pattern, v, why) in r.parts {
            var found = [pattern]
            if pattern.contains("*") { let dir = (pattern as NSString).deletingLastPathComponent, end = String((pattern as NSString).lastPathComponent.dropFirst()); found = names(dir.isEmpty ? path : path + "/" + dir).filter { !$0.hasPrefix(".") && $0.hasSuffix(end) }.map { dir.isEmpty ? $0 : dir + "/" + $0 } }
            for n in found where Finder.isRealFolder(path + "/" + n) && !out.contains(where: { $0.name == n }) { out.append(HiddenPart(path: path + "/" + n, name: n, verdict: v, why: why)) }
        }
        return out
    }
    /// The programs that stand in it, hold one of its files or were started with one of its paths, with their project if it is known.
    static func users(_ path: String, _ ps: [Proc], _ roots: [String]) -> [String] {
        func inside(_ s: String) -> Bool { s == path || s.hasPrefix(path + "/") }
        var out: [String] = []
        for p in ps where p.id.pid != getpid() {
            guard p.cwd.map(inside) == true || inside(p.path) || p.open.contains(where: inside) || p.args.contains(where: { a in inside(a) || a.split(separator: "=").last.map { inside(String($0)) } == true }) else { continue }
            let project = roots.lazy.compactMap { r in p.cwd.flatMap { $0.hasPrefix(r + "/") ? String($0.dropFirst(r.count + 1).prefix { $0 != "/" }) : nil } }.first { !$0.hasPrefix(".") }
            let n = (p.name.isEmpty ? L("un procés") : p.name) + (project.map { " · \($0)" } ?? ""); if !out.contains(n) { out.append(n) }
        }
        return out.sorted()
    }
    /// The last change in it or two levels down. Reading everything would take minutes.
    static func touched(_ path: String) -> Date? {
        var newest = 0, left = 4000
        func look(_ p: String, _ depth: Int) { var s = stat(); guard left > 0, lstat(p, &s) == 0 else { return }; left -= 1; newest = max(newest, s.st_mtimespec.tv_sec); if depth < 2, s.st_mode & S_IFMT == S_IFDIR { for n in names(p) where n != ".DS_Store" { look(p + "/" + n, depth + 1) } } }
        look(path, 0); return newest > 0 ? Date(timeIntervalSince1970: TimeInterval(newest)) : nil
    }
    /// Everything hidden in the home folder and beside the projects, as it is now. Sizes come from the last measure.
    static func list(home: String, roots: [String], _ ps: [Proc], _ t: Traces, _ g: Ledger) -> [Hidden] {
        var out: [Hidden] = []
        for (dir, isHome) in [(home, true)] + roots.filter({ $0 != home }).map({ ($0, false) }) {
            for n in names(dir) where n.hasPrefix(".") && n != Finder.holding && n != ".localized" {
                let p = dir + "/" + n, trash = isHome && n == ".Trash", folder = Finder.isRealFolder(p), inside = folder && !trash ? names(p) : [], r = Catalog.rule(n, home: isHome, inside: inside)
                let who = trash ? [] : users(p, ps, roots); func now(_ v: Verdict) -> Verdict { v == .free && !who.isEmpty ? .later : v }
                let parts = Self.parts(p, r).map { x in HiddenPart(path: x.path, name: x.name, verdict: now(x.verdict), why: x.why, bytes: g.parts[x.path], ties: t.of(x.path, home: home)) }.sorted { ($0.bytes ?? 0, $1.name) > ($1.bytes ?? 0, $0.name) }
                var v = now(r.verdict), why = r.why
                if v == .partly, parts.isEmpty { v = .keep; why = L("Ara no hi ha res que es pugui tornar a baixar") } else if v == .partly, !who.isEmpty { v = .later }
                if r.tag == .unknown, folder, inside.isEmpty { why = L("És buida, però no se sap de què és") }
                out.append(Hidden(path: p, name: n, tag: r.tag, verdict: v, why: why, tool: r.tool, bytes: g.days[p]?.last?.bytes, grown: g.grown(p), touched: trash ? nil : touched(p), users: who, ties: t.of(p, home: home), parts: parts))
            }
        }
        return out.sorted { ($0.bytes ?? 0, $1.path) > ($1.bytes ?? 0, $0.path) }
    }
    /// Measures one entry, and each of its parts on the way, reading everything once.
    static func measure(_ path: String, parts: [String]) -> (bytes: Int64, parts: [String: Int64]) {
        var found: [String: Int64] = [:]
        func go(_ p: String) -> Int64 {
            var s = stat(); guard lstat(p, &s) == 0 else { return 0 }; if s.st_mode & S_IFMT != S_IFDIR { return Int64(s.st_blocks) * 512 }
            if parts.contains(p) { let b = Int64(cw_measure(p).bytes); found[p] = b; return b }
            if parts.contains(where: { $0.hasPrefix(p + "/") }) { return names(p).reduce(0) { $0 + go(p + "/" + $1) } }
            return Int64(cw_measure(p).bytes)
        }
        let b = go(path); return (b, found)
    }
}

/// Keeps the list of hidden files up to date: who uses them whenever somebody is looking, and how big they are once a day.
@MainActor final class Attic: ObservableObject {
    @Published private(set) var items: [Hidden] = []
    @Published private(set) var looked = false
    /// What is being measured now, and how much of the round is done
    @Published private(set) var measuring: (name: String, done: Double)?
    @Published private(set) var ledger: Ledger
    private let file: URL; private var traces = Traces(), traced: Date?, looking = false
    var visible = false
    init(_ support: URL) { file = support.appendingPathComponent("ocults.json"); ledger = (try? JSONDecoder().decode(Ledger.self, from: Data(contentsOf: file))) ?? Ledger() }
    var freeable: Int64 { items.reduce(0) { $0 + $1.freeable } }
    var total: Int64 { items.reduce(0) { $0 + ($1.bytes ?? 0) } }

    func beat(_ roots: [String], _ processes: @escaping () -> [Proc]) {
        if visible { look(roots, processes) }
        if ledger.at.map({ Date().timeIntervalSince($0) > 86_400 }) ?? true, !ProcessInfo.processInfo.isLowPowerModeEnabled { measure(roots) }
    }
    func look(_ roots: [String], _ processes: @escaping () -> [Proc]) {
        guard !looking else { return }; looking = true; let home = Agents.home, g = ledger, old = traced.map { Date().timeIntervalSince($0) < 600 } ?? false ? traces : nil
        Task { let (l, t) = await Task.detached(priority: .utility) { let t = old ?? Traces.read(roots); return (HiddenFiles.list(home: home, roots: roots, processes(), t, g), t) }.value
            if old == nil { traces = t; traced = Date() }; if items != l { items = l }; looked = true; looking = false }
    }
    func measure(_ roots: [String]) {
        guard measuring == nil, !Model.readOnly else { return }; measuring = ("", 0); let home = Agents.home
        Task {
            let jobs = await Task.detached(priority: .background) { HiddenFiles.list(home: home, roots: roots, [], Traces(), Ledger()).filter { $0.path != home + "/.Trash" }.map { ($0.path, $0.name, $0.parts.map(\.path)) } }.value
            for (k, j) in jobs.enumerated() {
                measuring = (j.1, Double(k) / Double(jobs.count)); let r = await Task.detached(priority: .background) { HiddenFiles.measure(j.0, parts: j.2) }.value
                ledger.note(j.0, r.bytes); ledger.parts = ledger.parts.filter { !$0.key.hasPrefix(j.0 + "/") }.merging(r.parts) { $1 }
                if let i = items.firstIndex(where: { $0.path == j.0 }) { items[i].bytes = r.bytes; items[i].grown = ledger.grown(j.0); for p in items[i].parts.indices { items[i].parts[p].bytes = r.parts[items[i].parts[p].path] } }
            }
            ledger.trim(Set(jobs.map(\.0))); ledger.at = Date(); measuring = nil
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true); try? JSONEncoder().encode(ledger).write(to: file, options: .atomic)
        }
    }
}
