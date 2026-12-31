import AppKit
import SwiftUI
import Darwin
import MachO

/// A try, for measuring (`--demo-try still`): words and symbols that change do so at once, without macOS drawing the way there.
struct StillWords: ViewModifier {
    func body(content: Content) -> some View {
        if DemoSpeed.tries.contains("still") { content.contentTransition(.identity) } else { content }
    }
}

/// For measuring only (`--demo-waits`, also without sample data): each time the main thread waits for somebody else for longer
/// than you'd notice, this says for how long and for whom, and each time it's busy for long too, what with. A second thread looks
/// at where the main one is. (Only names of code are written down, never what's on your lists.)
enum DemoWaits {
    /// Turns that waited less than this (in ms) aren't worth a word, and neither is one wait shorter than that, or work.
    private static let least: Double = 30, one: Double = 12, long: Double = 80
    private static let deep = 200, looks = 600

    private static var main: thread_act_t = 0
    private static var top: UInt = 0, bottom: UInt = 0
    /// When this turn of the main thread began (0: it rests), and what it had worked by then.
    private static var began: UInt64 = 0, worked: UInt64 = 0
    /// What the last turns were like, for the second thread to add the places to: when it began, how long it took and worked.
    private static let turns = 64
    private static let over = UnsafeMutablePointer<(turn: UInt64, all: Double, busy: Double)>.allocate(capacity: turns)
    private static var overs = 0
    /// Where Listy's own code is.
    private static var own: Range<UInt> = 0..<0

    // (Only the second thread writes these. Room for the addresses is made beforehand: while the main thread is held, nothing may
    // be asked for.)
    private static let way = UnsafeMutablePointer<UInt>.allocate(capacity: deep)
    private static let seen = UnsafeMutablePointer<UInt>.allocate(capacity: deep * looks)
    private static let lengths = UnsafeMutablePointer<Int>.allocate(capacity: looks)
    private static var count = 0, skip = 1, turned = 0
    private static var steps = 0
    private static var turn: UInt64 = 0
    /// Since when it's been waiting (0: it isn't), and how many looks in a row found it that way.
    private static var since: UInt64 = 0, still = 0
    private static var before: Int64 = -1

    static func start() {
        guard CommandLine.arguments.contains("--demo-waits"), main == 0 else { return }
        main = pthread_mach_thread_np(pthread_self())
        top = UInt(bitPattern: pthread_get_stackaddr_np(pthread_self()))
        bottom = top - UInt(pthread_get_stacksize_np(pthread_self()))
        // (All of it is made now, because nothing may be made while the main thread is held.)
        way.initialize(repeating: 0, count: deep)
        seen.initialize(repeating: 0, count: deep * looks)
        lengths.initialize(repeating: 0, count: looks)
        over.initialize(repeating: (0, 0, 0), count: turns)
        if let mine = _dyld_get_image_header(0) {
            var size: UInt = 0
            let code = mine.withMemoryRebound(to: mach_header_64.self, capacity: 1) { getsectiondata($0, "__TEXT", "__text", &size) }
            if let code { own = UInt(bitPattern: code)..<(UInt(bitPattern: code) + size) }
        }
        // (The first turn is everything until it rests for the first time.)
        worked = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        began = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let woke = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, CFIndex.min) { _, _ in
            worked = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            began = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        }
        let rests = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max) { _, _ in rested() }
        CFRunLoopAddObserver(CFRunLoopGetMain(), woke, .commonModes)
        CFRunLoopAddObserver(CFRunLoopGetMain(), rests, .commonModes)
        say("SLOW watching")
        let eyes = Thread {
            while true {
                usleep(3_000)
                look()
            }
        }
        eyes.qualityOfService = .userInteractive
        eyes.start()
    }

    /// A line in the log that the tries read. (Two threads write in it, so each line goes in at once.)
    static func say(_ line: String) {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("listy-demo-events.log").path
        let file = open(path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
        guard file >= 0 else { return }
        let text = Array((line + "\n").utf8)
        write(file, text, text.count)
        close(file)
    }

    private static func ms(_ ns: UInt64) -> Double { Double(ns) / 1_000_000 }

    private static func rested() {
        let b = began
        guard b > 0 else { return }
        over[overs % turns] = (b, ms(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - b), ms(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - worked))
        overs += 1
        began = 0
    }

    /// Is it waiting right now, and was it already the last time? Then where. (It is if it hasn't worked at all since.) When it
    /// works, where too.
    private static func look() {
        let b = began
        if b != turn { finish() }
        guard b > 0 else {
            turn = 0
            return
        }
        turn = b
        var info = thread_basic_info()
        var size = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
        let told = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { thread_info(main, thread_flavor_t(THREAD_BASIC_INFO), $0, &size) }
        }
        guard told == KERN_SUCCESS else { return }
        let done = Int64(info.user_time.seconds + info.system_time.seconds) * 1_000_000 + Int64(info.user_time.microseconds + info.system_time.microseconds)
        let same = done == before && info.run_state == TH_STATE_WAITING
        before = done
        if same {
            if still == 0 { since = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
            still += 1
            guard still == 2, thread_suspend(main) == KERN_SUCCESS else { return }
            steps = walk()
            thread_resume(main)
            return
        }
        waited()
        // (In a long turn, every second look is kept, then every fourth.)
        turned += 1
        guard turned % skip == 0, thread_suspend(main) == KERN_SUCCESS else { return }
        steps = walk()
        thread_resume(main)
        if count == looks {
            for i in 0..<(looks / 2) {
                lengths[i] = lengths[2 * i]
                (seen + i * deep).update(from: seen + 2 * i * deep, count: deep)
            }
            count = looks / 2
            skip *= 2
        }
        lengths[count] = steps
        (seen + count * deep).update(from: way, count: steps)
        count += 1
    }

    /// It goes on: for whom it waited, when that was long.
    private static func waited() {
        defer { still = 0 }
        guard still >= 2 else { return }
        let took = ms(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - since)
        if took >= one { say(String(format: "SLOW   %.0f ms at ", took) + names()) }
    }

    /// A turn is over: what it was busy with, when that was long.
    private static func finish() {
        waited()
        if turn > 0, let it = (0..<turns).map({ over[$0] }).first(where: { $0.turn == turn }) {
            if it.all - it.busy > least { say(String(format: "SLOW waited %.0f of %.0f ms", it.all - it.busy, it.all)) }
            if it.busy > long { say(String(format: "SLOW worked %.0f ms: ", it.busy) + busy()) }
        }
        count = 0
        skip = 1
        turned = 0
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

    /// Whose code is at an address, and what it's called. (Asking takes a while, so it's kept.)
    private static func place(_ at: UInt) -> (file: String, name: String)? {
        if let kept = places[at] { return kept }
        var info = Dl_info()
        guard let p = UnsafeRawPointer(bitPattern: at), dladdr(p, &info) != 0, let file = info.dli_fname else { return nil }
        let it = (file: String(cString: file).split(separator: "/").last.map(String.init) ?? "?", name: info.dli_sname.map { String(cString: $0) } ?? "?")
        places[at] = it
        return it
    }
    private static var places: [UInt: (file: String, name: String)] = [:]

    /// Whose code that was, from the outside in ("SwiftUI > QuartzCore > …"), the last few names in it, and Listy's own.
    private static func names() -> String {
        var who: [String] = [], own: [String] = [], last: [String] = []
        for i in (0..<steps).reversed() {
            guard let p = place(way[i]) else { continue }
            if who.last != p.file { who.append(p.file) }
            if p.file == "Listy" { own.append(p.name) }
            if i < 6 { last.append(p.name) }
        }
        return who.suffix(12).joined(separator: " > ") + " | " + last.joined(separator: " < ") + " | own: " + own.suffix(5).joined(separator: " ")
    }

    /// What a long turn was busy with: Listy's own code that was found most often, wherever that was called from, and whose code
    /// was running at the end of it.
    private static func busy() -> String {
        var own: [String: Int] = [:], last: [String: Int] = [:]
        for i in 0..<count {
            var mine = Set<String>()
            for k in 0..<lengths[i] where Self.own.contains(seen[i * deep + k]) {
                if let p = place(seen[i * deep + k]) { mine.insert(p.name) }
            }
            for m in mine { own[m, default: 0] += 1 }
            last[lengths[i] > 0 ? place(seen[i * deep])?.file ?? "?" : "?", default: 0] += 1
        }
        func most(_ d: [String: Int], _ n: Int) -> String {
            d.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(n).map { "\($0.value)x \($0.key)" }.joined(separator: ", ")
        }
        return "\(count) looks | \(most(last, 6)) | own: \(most(own, 14))"
    }
}
