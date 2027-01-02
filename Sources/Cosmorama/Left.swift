import Foundation

/// Development tools that outlived whatever started them, and commands that only look something up and never came back.
enum Left {
    /// After this long a tool with nobody above it is listed. Only a person stops it: it may hold data that is not saved.
    static let age: TimeInterval = 7200
    /// A command that should take seconds. After this long doing nothing it is hung, and stopping it loses nothing.
    static let hung: TimeInterval = 600

    /// What `Procs.tool` does not know: emulators and Xcode jobs.
    static func tool(_ p: Proc) -> Tool? {
        guard p.ppid == 1, query(p) == nil else { return nil }
        let words = Array(p.args.dropFirst())
        func base(_ s: String) -> String { (s as NSString).lastPathComponent }
        if p.name == "java" { return words.contains { $0.hasSuffix(".jar") && ($0.contains("/firebase/emulators/") || base($0).hasPrefix("cloud-firestore-emulator") || base($0).hasPrefix("firebase-database-emulator")) } ? .firebase : nil }
        if p.name == "node" { let s = base(words.first { !$0.hasPrefix("-") } ?? ""); return (s == "firebase" || s == "firebase.js") && words.contains { $0.hasPrefix("emulators:") } ? .firebase : nil }
        if p.name.hasPrefix("qemu-system-") || (p.name == "emulator" && words.contains { $0 == "-avd" || $0.hasPrefix("@") }) { return .android }
        return ["xcodebuild", "xctest", "XCTRunner"].contains(p.name) || p.name.hasSuffix("UITests-Runner") ? .xcode : nil
    }
    /// As it would be typed: «simctl list». Nil if it could change anything.
    static func query(_ p: Proc) -> String? {
        var tool = p.name, words = Array(p.args.dropFirst())
        if ["bash", "sh", "zsh"].contains(tool) {        // «bash /…/simctl list», never «bash -c "simctl list; …"», which can do more
            guard let f = words.first, !f.hasPrefix("-") else { return nil }; tool = (f as NSString).lastPathComponent; words.removeFirst()
        }
        if tool == "xcrun" { guard let f = words.first, !f.hasPrefix("-") else { return nil }; tool = f; words.removeFirst() }
        switch tool {
        case "simctl", "xctrace": return words.first == "list" ? tool + " list" : nil
        case "adb": return words.first == "devices" ? "adb devices" : nil
        case "devicectl": return words.starts(with: ["list", "devices"]) ? "devicectl list devices" : nil
        case "xcodebuild": return words == ["-version"] || words == ["-showsdks"] ? "xcodebuild " + words[0] : nil
        case "emulator": return words == ["-list-avds"] ? "emulator -list-avds" : nil
        default: return nil
        }
    }
}

/// Devices somebody has asked Laborama's queue for, if it is installed: what runs on them has not been forgotten.
struct Turns: Equatable {
    static let file = NSHomeDirectory() + "/apps/.device-broker/state.json"
    /// The port of the emulator of the queue, while it is on.
    var port: String?, apple = false
    init() {}
    init(_ data: Data?) {
        guard let data, let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        func taken(_ group: String, _ key: String) -> [String: Any]? { guard let d = (all[group] as? [String: Any])?[key] as? [String: Any], d["lease"] is [String: Any] || d["ours"] as? Bool == true else { return nil }; return d }
        port = (taken("sims", "android-emu")?["udid"] as? String)?.split(separator: "-").last.map(String.init)
        apple = taken("sims", "ios-sim") != nil || taken("devices", "iphone") != nil
    }
    static func now() -> Turns { Turns(FileManager.default.contents(atPath: file)) }
    func hold(_ t: Tool, _ p: Proc) -> Bool {
        if t == .xcode { return apple }
        guard t == .android, let port, let k = p.args.firstIndex(of: "-port"), k + 1 < p.args.count else { return false }
        return p.args[k + 1] == port
    }
}
