import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Signing in to AnimoSpace, what's read with it, and what happens when a part of it can't be. No network, and a pretend
    /// Keychain.
    @MainActor
    struct SignInTests {
        // MARK: Whose sign-in it is

        /// Only the site of an address counts, the way it's typed or copied from the browser.
        @Test func testASchoolsAddress() {
            func site(_ typed: String) -> String? { CanvasSession.site(typed)?.absoluteString }
            #expect(site("https://dlsu.instructure.com") == "https://dlsu.instructure.com")
            #expect(site(" https://DLSU.instructure.com/courses/12/assignments?x=1#top ") == "https://dlsu.instructure.com")
            #expect(site("https://school.example.edu:8443/login") == "https://school.example.edu:8443")
            #expect(site("https://someone:secret@school.example.edu/") == "https://school.example.edu")
            #expect(site("http://dlsu.instructure.com") == nil)
            #expect(site("dlsu.instructure.com") == nil)
            #expect(site("") == nil)
            // The way it's kept once you're done typing.
            #expect(CanvasSession.address(typed: " dlsu.instructure.com/ ") == "https://dlsu.instructure.com")
            #expect(CanvasSession.address(typed: "https://DLSU.instructure.com/login") == "https://dlsu.instructure.com")
            #expect(CanvasSession.address(typed: "http://dlsu.instructure.com") == "http://dlsu.instructure.com", "it stays, to be put right")
            #expect(CanvasSession.address(typed: "  ") == nil)
        }

        @Test func testASignInIsKeptWithItsSchool() {
            let kept = SavedSignIn(site: CanvasSession.site("https://dlsu.instructure.com"), cookies: "a=b; c=d")
            #expect(SavedSignIn(kept.text) == kept)
            // From before Listy wrote the school down.
            #expect(SavedSignIn("a=b; c=d") == SavedSignIn(site: nil, cookies: "a=b; c=d"))
        }

        /// Another address in Options never gets the sign-in of your school, not even while you're typing it.
        @Test func testASignInNeverGoesToAnotherSchool() {
            var c = Config()
            c.soundEffects = false
            c.canvasBaseURL = "https://dlsu.instructure.com"
            let settings = ConfigStore(demo: true, initial: c)
            Keychain.set("a=b", for: .canvasSession)
            defer {
                Keychain.set(nil, for: .canvasSession)
                Sounds.enabled = true
            }
            let school = CanvasSession(store: settings)
            school.wake()
            #expect(school.client()?.base.absoluteString == "https://dlsu.instructure.com")
            for typed in ["https://dlsu.instructure.co", "https://other.example.edu", "https://", ""] {
                settings.config.canvasBaseURL = typed
                let reads = school.client() != nil
                #expect(!reads, "\(typed)")
            }
            school.addressChanged()
            #expect(school.needsSignIn)
            // It's still there for its own school, and the next time Listy opens it still knows which that is.
            settings.config.canvasBaseURL = "https://DLSU.instructure.com/"
            school.addressChanged()
            #expect(school.client() != nil)
            settings.config.canvasBaseURL = "https://other.example.edu"
            let next = CanvasSession(store: settings)
            next.wake()
            let reads = next.client() != nil
            #expect(!reads)
        }

        /// You sign out, or pick another school, while AnimoSpace is still answering: that sign-in doesn't come back.
        @Test func testASignInThatsNoLongerWanted() {
            var c = Config()
            c.canvasBaseURL = "https://dlsu.instructure.com"
            let settings = ConfigStore(demo: true, initial: c)
            Keychain.set(nil, for: .canvasSession)
            defer { Keychain.set(nil, for: .canvasSession) }
            let school = CanvasSession(store: settings)
            let new = SavedSignIn(site: CanvasSession.site("https://dlsu.instructure.com"), cookies: "a=b")
            let asked = school.round
            settings.config.canvasBaseURL = "https://other.example.edu"
            school.addressChanged()
            let late = school.keep(new, as: "Ana", asked: asked)
            #expect(!late)
            #expect(school.cookies == nil && !school.isSignedIn)
            settings.config.canvasBaseURL = "https://dlsu.instructure.com"
            let wanted = school.keep(new, as: "Ana", asked: school.round)
            #expect(wanted)
            #expect(school.signIn == new)
        }

        /// A sign-in page that sends you on before it's done loading isn't the end of signing in.
        @Test func testAPageThatMovesOn() {
            #expect(!WebSignIn.isOver(URLError(.cancelled)))
            #expect(WebSignIn.isOver(URLError(.notConnectedToInternet)))
            #expect(WebSignIn.isOver(URLError(.timedOut)))
        }

        /// Asking too much in a short time isn't being signed out.
        @Test func testBusyIsNotSignedOut() {
            #expect(HTTPError(status: 401, body: "").isRefused)
            #expect(HTTPError(status: 403, body: "{\"status\":\"unauthorized\"}").isRefused)
            #expect(!HTTPError(status: 403, body: "403 Forbidden (Rate Limit Exceeded)").isRefused)
            #expect(HTTPError(status: 429, body: "").isTooMuch)
            #expect(!HTTPError(status: 500, body: "").isRefused)
        }

        // MARK: What's read

        /// What a course hides is empty. What couldn't be read never is.
        @Test func testAPartThatCantBeRead() async {
            func read(_ error: Error, needed: Bool = false) async -> [Int]? {
                try? await CanvasReader.part(needed: needed) { () async throws -> [Int] in throw error }
            }
            for status in [401, 403, 404] {
                let hidden = await read(HTTPError(status: status, body: ""))
                #expect(hidden == [], "\(status)")
            }
            let offline = await read(URLError(.notConnectedToInternet))
            #expect(offline == nil)
            let busy = await read(HTTPError(status: 403, body: "403 Forbidden (Rate Limit Exceeded)"))
            #expect(busy == nil)
            let over = await read(HTTPError(status: 401, body: "{\"status\":\"unauthenticated\"}"))
            #expect(over == nil, "the sign-in ended halfway")
            let broken = await read(HTTPError(status: 500, body: "")), work = await read(HTTPError(status: 500, body: ""), needed: true)
            #expect(broken == [])
            #expect(work == nil, "your work is never \"nothing\"")
        }

        /// One course that hides its announcements doesn't take the others' away.
        @Test func testOneCourseHidesItsAnnouncements() async throws {
            let news = try await CanvasReader.announcements(of: ["course_1", "course_2", "course_3"]) { (codes: [String]) async throws -> [String] in
                if codes.contains("course_2") { throw HTTPError(status: 403, body: "") }
                return codes.map { "news of " + $0 }
            }
            #expect(news == ["news of course_1", "news of course_3"])
        }

        /// Two courses with one code: a task's own link says which it's from.
        @Test func testTheCourseATaskIsFrom() {
            let library = LibraryStore()
            library.load(courses: [CourseLibrary(id: "1", code: "FDNACCT", name: "Last term"), CourseLibrary(id: "2", code: "FDNACCT", name: "This term"),
                                   CourseLibrary(id: "3", code: "FDNECON", name: "Economics")], undated: [])
            func course(_ link: String?, _ code: String?) -> String? {
                var e = SourceEntry(id: "canvas:1", source: .canvas, title: "Quiz", start: Date())
                e.canvasURL = link.flatMap { URL(string: $0) }
                e.course = code
                return library.library(for: DeadlineGroup(entries: [e]))?.name
            }
            #expect(course("https://dlsu.instructure.com/courses/2/quizzes/9", "FDNACCT") == "This term")
            #expect(course("https://dlsu.instructure.com/courses/9/quizzes/9", "FDNACCT") == nil, "not another course's files")
            #expect(course("https://dlsu.instructure.com/calendar", "FDNECON") == "Economics")
            #expect(course(nil, "FDNACCT") == "Last term")
            #expect(course(nil, "FDNECON") == "Economics")
            #expect(course(nil, nil) == nil)
        }

        /// Excused, or graded on paper: there's nothing left to do. Missing work can have a zero and still be handed in.
        @Test func testWorkThatsOver() throws {
            func over(_ json: String) throws -> String? {
                try JSONDecoder().decode([CanvasClient.Submissions].self, from: Data("[\(json)]".utf8)).first?.over
            }
            #expect(try over(#"{"submitted":true,"graded":true}"#) == "Submitted")
            #expect(try over(#"{"submitted":false,"excused":true}"#) == "Excused")
            #expect(try over(#"{"submitted":false,"graded":true,"missing":false}"#) == "Graded")
            #expect(try over(#"{"submitted":false,"graded":true,"missing":true}"#) == nil)
            #expect(try over(#"{"submitted":false}"#) == nil)
            #expect(try over("false") == nil)
        }

        // MARK: The printer's pad

        /// A time the way people type it. One without end doesn't stop Listy.
        @Test func testTypedTimes() {
            func minutes(_ typed: String) -> Int? { ReceiptFormat.minutes(from: typed) }
            #expect(minutes("30 min") == 30)
            #expect(minutes("1.5h") == 90)
            #expect(minutes("1 hr 30 mins") == 90)
            #expect(minutes("2 hours") == 120)
            #expect(minutes("999999999999999999h") == nil)
            #expect(minutes("99999999999999999999") == nil)
            #expect(minutes("30:00") == nil, "more than a day")
            #expect(minutes("25.5h") == nil)
            #expect(minutes("half an hour") == nil)
        }
    }
}
