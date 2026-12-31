import AppKit
import SwiftUI
import Darwin

/// A try, for measuring (`--demo-try still`): words and symbols that change do so at once, without macOS drawing the way there.
struct StillWords: ViewModifier {
    func body(content: Content) -> some View {
        if DemoSpeed.tries.contains("still") { content.contentTransition(.identity) } else { content }
    }
}

/// For measuring only (`--demo-waits`, sample data only): each time the main thread waits for somebody else for longer than
/// you'd notice, this says for how long and for whom, and each time it's busy for long too. A second thread looks at where the
/// main one is.
enum DemoWaits {
    /// Waits shorter than this (in ms) aren't worth a word, and neither is work shorter than that.
    private static let least: Double = 30, long: Double = 250
    private static let deep = 200

    private static var main: thread_act_t = 0
    private static var top: UInt = 0, bottom: UInt = 0
    /// When this turn of the main thread began (0: it rests), and what it had worked by then.
    private static var began: UInt64 = 0, worked: UInt64 = 0

    // (Only the second thread writes these. Room for the addresses is made beforehand: while the main thread is held, nothing may
    // be asked for.)
    private static let way = UnsafeMutablePointer<UInt>.allocate(capacity: deep)
    private static var steps = 0
    private static var turn: UInt64 = 0
    /// How many looks in a row found it waiting, the most of them in this turn, and whether we know where.
    private static var still = 0, longest = 0, known = false
    private static var before: Int64 = -1

    static func start() {
        guard Demo.isOn, CommandLine.arguments.contains("--demo-waits"), main == 0 else { return }
        main = pthread_mach_thread_np(pthread_self())
        top = UInt(bitPattern: pthread_get_stackaddr_np(pthread_self()))
        bottom = top - UInt(pthread_get_stacksize_np(pthread_self()))
        let woke = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, CFIndex.min) { _, _ in
            worked = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            began = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        }
        let rests = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max) { _, _ in rested() }
        CFRunLoopAddObserver(CFRunLoopGetMain(), woke, .commonModes)
        CFRunLoopAddObserver(CFRunLoopGetMain(), rests, .commonModes)
        let looks = Thread {
            while true {
                usleep(4_000)
                look()
            }
        }
        looks.qualityOfService = .userInteractive
        looks.start()
    }

    private static func rested() {
        let b = began
        guard b > 0 else { return }
        let all = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - b) / 1_000_000
        let busy = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - worked) / 1_000_000
        began = 0
        if all - busy > least {
            Demo.log(String(format: "SLOW waited %.0f of %.0f ms: ", all - busy, all) + (steps == 0 || turn != b ? "nobody saw where" : names()))
        }
        if busy > long { Demo.log(String(format: "SLOW worked %.0f ms", busy)) }
    }

    /// Is it waiting right now, and was it already the last time? Then where. (It is if it hasn't worked at all since.)
    private static func look() {
        let b = began
        guard b > 0 else {
            still = 0
            return
        }
        if b != turn {
            turn = b
            steps = 0
            still = 0
            longest = 0
        }
        var info = thread_basic_info()
        var size = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
        let told = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { thread_info(main, thread_flavor_t(THREAD_BASIC_INFO), $0, &size) }
        }
        guard told == KERN_SUCCESS else { return }
        let done = Int64(info.user_time.seconds + info.system_time.seconds) * 1_000_000 + Int64(info.user_time.microseconds + info.system_time.microseconds)
        let same = done == before && info.run_state == TH_STATE_WAITING
        before = done
        guard same else {
            still = 0
            known = false
            return
        }
        still += 1
        guard still >= 2, still > longest else { return }
        longest = still
        guard !known, thread_suspend(main) == KERN_SUCCESS else { return }
        steps = walk()
        thread_resume(main)
        known = true
    }

    /// From where it is, back to where it began. (Nothing in here may ask for memory or a lock.)
    private static func walk() -> Int {
        var at: UInt = 0, frame: UInt = 0
        #if arch(arm64)
        var s = arm_thread_state64_t()
        var n = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        let told = withUnsafeMutablePointer(to: &s) { p in
            p.withMemoryRebound(to: natural_t.self, capacity: Int(n)) { thread_get_state(main, thread_state_flavor_t(ARM_THREAD_STATE64), $0, &n) }
        }
        at = UInt(s.__pc)
        frame = UInt(s.__fp)
        #else
        var s = x86_thread_state64_t()
        var n = mach_msg_type_number_t(MemoryLayout<x86_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        let told = withUnsafeMutablePointer(to: &s) { p in
            p.withMemoryRebound(to: natural_t.self, capacity: Int(n)) { thread_get_state(main, thread_state_flavor_t(x86_THREAD_STATE64), $0, &n) }
        }
        at = UInt(s.__rip)
        frame = UInt(s.__rbp)
        #endif
        guard told == KERN_SUCCESS else { return 0 }
        way[0] = at & 0x7FFF_FFFF_FFFF
        var count = 1
        while count < deep, frame > bottom, frame < top - 16, frame % 8 == 0, let p = UnsafePointer<UInt>(bitPattern: frame) {
            way[count] = p[1] & 0x7FFF_FFFF_FFFF
            count += 1
            let next = p[0] & 0x7FFF_FFFF_FFFF
            guard next > frame else { break }
            frame = next
        }
        return count
    }

    /// Whose code that was, from the outside in ("SwiftUI > QuartzCore > …"), the last few names in it, and Listy's own.
    private static func names() -> String {
        var who: [String] = [], own: [String] = [], last: [String] = []
        for i in (0..<steps).reversed() {
            var info = Dl_info()
            guard let p = UnsafeRawPointer(bitPattern: way[i]), dladdr(p, &info) != 0, let file = info.dli_fname else { continue }
            let name = String(cString: file).split(separator: "/").last.map(String.init) ?? "?"
            if who.last != name { who.append(name) }
            let said = info.dli_sname.map { String(cString: $0) } ?? "?"
            if name == "Listy" { own.append(said) }
            if i < 6 { last.append(said) }
        }
        return who.suffix(12).joined(separator: " > ") + " | " + last.joined(separator: " < ") + " | own: " + own.suffix(5).joined(separator: " ")
    }
}
