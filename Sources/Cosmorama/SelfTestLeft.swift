import Foundation

/// Emulators, Xcode jobs and hung commands. Nothing is started: only made-up lists of processes.
extension SelfTest {
    nonisolated static func leftovers(_ check: (Bool, String) -> Void) {
        let born = Date(timeIntervalSince1970: 1)
        func q(_ path: String, _ a: String..., ppid: Int32 = 1, pid: Int32 = 900, cwd: String? = "/w/poker") -> Proc { Proc(id: .init(pid: pid, start: 1_000_000), ppid: ppid, path: path, args: a, cwd: cwd) }
        func after(_ minutes: Double, _ l: Proc..., turns: Turns = Turns()) -> [Worker] { var a = Activity(); a.note(l, now: born); let t = born + minutes * 60; a.note(l, now: t); return a.workers(l, roots: ["/w"], minutes: 60, turns: turns, now: t) }
        let fire = q("/j/java", "java", "-jar", "/u/.cache/firebase/emulators/firebase-database-emulator-v4.11.2.jar", "--port", "9017"), f = after(121, fire).first
        check(f?.tool == .firebase && f?.stale == true && f?.project == "poker" && f?.stuck == false && f?.gate != .ready && f?.gate.allowed == true, "a Firebase emulator nobody looks after is told after two hours, and only stopped by hand")
        check(after(119, fire).isEmpty && after(121, q("/j/java", "java", "-jar", "x.jar")).isEmpty && after(121, q("/n/node", "node", "/b/firebase", "deploy")).isEmpty, "not before, nor any other Java or Firebase command")
        var used = fire; used.clients = 1; check(after(121, used).first?.gate.allowed == false, "never with somebody connected to it")
        var owned = fire; owned.ppid = 70; check(after(121, owned, q("/n/node", "node", pid: 70)).isEmpty, "nor while whatever started it is there")
        var emu = q("/sdk/qemu-system-aarch64", "qemu", "-avd", "Pixel", "-port", "5580"); emu.clients = 1; let job = q("/x/xcodebuild", "xcodebuild", "test")
        check(after(121, emu).first?.tool == .android && after(121, emu).first?.gate.allowed == true && after(121, job).first?.tool == .xcode, "Android emulators, which always have adb connected, and Xcode tests too")
        let t = Turns(Data(#"{"devices":{},"sims":{"ios-sim":{"lease":{"who":"a"}},"android-emu":{"lease":null,"ours":true,"udid":"emulator-5580"}}}"#.utf8))
        check(after(121, emu, turns: t).isEmpty && after(121, job, turns: t).isEmpty && !after(121, q("/sdk/qemu-system-aarch64", "qemu", "-port", "5554"), turns: t).isEmpty && Turns(nil) == Turns(), "except those of a device somebody has asked for")
        let sim = q("/bin/bash", "/bin/bash", "/A/Xcode.app/usr/bin/simctl", "list", "devices", "--json", ppid: 70), s = after(11, sim).first
        check(after(9, sim).isEmpty && s?.tool == .query && s?.title == "simctl list" && s?.gate == .ready && s?.stale == false, "a lookup that has done nothing for ten minutes is hung, and can be stopped on its own")
        check(after(11, sim, q("/A/simctl", "simctl", "list", ppid: 900, pid: 901)).map(\.family.count) == [1], "it is listed once, with its children")
        var a = Activity(), busy = sim; a.note([busy], now: born); busy.cpu = 300; a.note([busy], now: born + 660); check(a.workers([busy], roots: [], minutes: 60, now: born + 660).first.map { $0.gate != .ready } == true, "not on its own if it is working")
        check([q("/bin/bash", "bash", "-c", "simctl list; rm x"), q("/A/simctl", "simctl", "boot", "list"), q("/s/adb", "adb", "install", "devices"), q("/s/adb", "adb", "-L", "tcp:5037", "fork-server", "server"), q("/x/xcodebuild", "xcodebuild", "-version", "test")].allSatisfy { Left.query($0) == nil }, "what could change something is never taken for a lookup")
    }
}
