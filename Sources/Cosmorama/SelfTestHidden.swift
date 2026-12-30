import Foundation

/// The rules for hidden files, in a pretend home folder.
enum HiddenTest {
    static func run(_ top: String, _ check: (Bool, String) -> Void) {
        let fm = FileManager.default, home = top + "/ocults/casa", w = top + "/ocults/feina"; try? fm.removeItem(atPath: top + "/ocults")
        func put(_ p: String, _ s: String = "x") { try? fm.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try? s.write(toFile: p, atomically: true, encoding: .utf8) }
        let wrap = "distributionUrl=https\\://services.gradle.org/distributions/gradle-9.4.1-bin.zip", big = String(repeating: "0123456789abcdef", count: 200_000)
        put(home + "/.gradle/caches/9.4.1/a.bin", big); put(home + "/.gradle/caches/9.3.1/a.bin"); put(home + "/.gradle/wrapper/dists/gradle-9.4.1-bin/x"); put(home + "/.gradle/gradle.properties")
        put(home + "/.ssh/id_rsa"); put(home + "/.desconegut/x"); put(home + "/.misteri/AuthKey_1.p8"); put(home + "/.thumbnails/x"); put(home + "/.omnisharp/server.pem"); put(home + "/.zshrc"); put(home + "/.bash_profile.bak-rvm"); put(home + "/visible/x"); put(home + "/.bundle/config"); try? fm.createDirectory(atPath: home + "/.buida", withIntermediateDirectories: true)
        put(w + "/joc/android/gradle/wrapper/gradle-wrapper.properties", wrap); put(w + "/web/bun.lock"); put(w + "/.claus/a.keystore"); put(w + "/.gradle/x"); put(w + "/.DS_Store"); put(home + "/.bun/install/cache/x")
        try? fm.createDirectory(atPath: w + "/joc/fastlane", withIntermediateDirectories: true); try? fm.createSymbolicLink(atPath: w + "/joc/fastlane/a.keystore", withDestinationPath: w + "/.claus/a.keystore")
        func p(_ path: String, _ a: String..., cwd: String? = nil) -> Proc { Proc(id: .init(pid: 900, start: 1), ppid: 1, path: path, args: a, cwd: cwd) }
        let t = Traces.read([w]); var g = Ledger(); func list(_ ps: [Proc] = []) -> [String: Hidden] { Dictionary(uniqueKeysWithValues: HiddenFiles.list(home: home, roots: [w], ps, t, g).map { (String($0.path.dropFirst(top.count + 8)), $0) }) }
        var l = list(); func v(_ n: String) -> Verdict? { l[n]?.verdict }
        check(l["casa/visible"] == nil && l.count == 14, "only what is hidden is listed (\(l.count))")
        check(v("casa/.ssh") == .keep && v("casa/.zshrc") == .keep && v("casa/.thumbnails") == .free && v("casa/.gradle") == .partly, "keys and settings stay, caches may go")
        check(v("casa/.desconegut") == .review && v("casa/.buida") == .review && v("casa/.bash_profile.bak-rvm") == .review && v("feina/.gradle") == .review, "what is not known is never green, nor a known name in another place")
        check(v("casa/.misteri") == .keep && l["casa/.misteri"]?.tag == .keys && v("casa/.omnisharp") == .keep && v("feina/.claus") == .keep, "a key inside is enough to keep it, even in a folder that could go")
        check(v("casa/.bundle") == .keep, "with nothing to fetch again there is nothing to delete")
        check(Catalog.atHome.values.allSatisfy { r in (r.tag == .keys || r.tag == .config) ? r.verdict == .keep : r.verdict != .free || r.tag == .cache || r.tag == .leftover } && Catalog.atHome.values.allSatisfy { !$0.why.isEmpty }, "no rule lets keys, settings or data go")
        let gr = l["casa/.gradle"]; check(gr?.ties.map(\.project) == ["joc"] && gr?.parts.first { $0.name == "caches/9.4.1" }?.ties.map(\.project) == ["joc"] && gr?.parts.first { $0.name == "caches/9.3.1" }?.ties.isEmpty == true && gr?.parts.first { $0.name.hasPrefix("wrapper") }?.ties.count == 1, "each Gradle version knows its projects")
        check(l["casa/.bun"]?.ties == [Tie(project: "web", proof: "bun.lock")] && l["feina/.claus"]?.ties.map(\.project) == ["joc"], "projects are tied by their lockfile and by their links")
        check(l["casa/.thumbnails"]?.ties.isEmpty == true && gr?.parts.contains { $0.name.contains("properties") } == false, "without proof there is no project, and settings are not among the parts")
        l = list([p("/j/java", "java", "-Dx=" + home + "/.gradle/caches/9.4.1/a.jar", cwd: w + "/joc"), p("/n/x", "x", cwd: home + "/.gradle-altre")])
        check(v("casa/.gradle") == .later && l["casa/.gradle"]?.users == ["java · joc"] && l["casa/.gradle"]?.parts.allSatisfy { $0.verdict == .later } == true && l["casa/.gradle"]?.freeable == 0, "in use now, nothing of it is green, and it says who")
        check(v("casa/.thumbnails") == .free, "the others stay as they were")
        let m = HiddenFiles.measure(home + "/.gradle", parts: [home + "/.gradle/caches/9.4.1", home + "/.gradle/caches/9.3.1"]); check(m.bytes >= 3_200_000 && m.bytes < 3_400_000 && (m.parts[home + "/.gradle/caches/9.4.1"] ?? 0) >= 3_200_000 && m.parts.count == 2, "measured once, with its parts")
        let day = Date(timeIntervalSince1970: 1_700_000_000), a = home + "/.gradle"; g.note(a, 100, now: day); check(g.grown(a) == nil, "one day says nothing about growth"); g.note(a, 150, now: day + 86_400); g.note(a, 170, now: day + 86_460); check(g.grown(a) == 70 && g.days[a]?.count == 2, "growth is told between days, one figure each")
        g.note(a, 500, now: day + 80 * 86_400); g.note(a, 450, now: day + 95 * 86_400); check(g.grown(a) == -50 && g.days[a]?.count == 2, "it compares 30 days and forgets after 90")
        g.parts = [a + "/x": 1, home + "/.fora/x": 1]; g.days[home + "/.fora"] = []; g.trim([a]); check(g.parts.count == 1 && g.days.count == 1, "forgets what is gone")
        check(Catalog.secret("AuthKey_X.p8") && Catalog.secret(".env.local") && !Catalog.secret(".env.example") && !Catalog.secret("keyboard.json"), "keys are told by their name")
        try? fm.removeItem(atPath: top + "/ocults")
    }
}
