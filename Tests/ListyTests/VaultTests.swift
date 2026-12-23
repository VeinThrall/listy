import Combine
import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Sign-ins and keys, kept in one Keychain item. A pretend Keychain here, never yours.
    @MainActor
    struct VaultTests {
        let service = "listy-tests"

        /// A pretend Keychain that counts how often it's asked, can refuse, and can keep you waiting for its question.
        final class Asked: @unchecked Sendable {
            var reads = 0
            var refusing: Set<String> = []
            /// Whether anything was read on the main thread, where macOS's question would freeze the window.
            var onMain = false
            /// The question is up: reading waits until it's answered.
            var question: DispatchSemaphore?

            /// Allowed.
            func answer() {
                let q = question
                question = nil
                q?.signal()
            }
        }

        func store(_ items: [String: String] = [:], asked: Asked = Asked()) -> KeychainStore {
            let inner = KeychainStore.memory(items, service: service)
            return KeychainStore(exists: inner.exists, read: { s, a in
                asked.reads += 1
                if Thread.isMainThread { asked.onMain = true }
                asked.question?.wait()
                return asked.refusing.contains(a) ? .refused : inner.read(s, a)
            }, write: inner.write, delete: inner.delete)
        }

        /// The Keychain of someone who's signed in to AnimoSpace, after an update.
        func signedIn(_ asked: Asked) -> KeychainStore {
            let s = store([:], asked: asked)
            SecretVault(service: service, items: s).set("cookies", for: "canvasSession")
            asked.reads = 0
            asked.onMain = false
            return s
        }

        /// Waits a moment for something to come true.
        func soon(_ done: () -> Bool) async -> Bool {
            for _ in 0..<600 {
                if done() { return true }
                try? await Task.sleep(nanoseconds: 5_000_000)
            }
            return done()
        }

        @Test func testItKeepsAndForgets() {
            let s = store()
            let v = SecretVault(service: service, items: s)
            #expect(v.get("a") == nil)
            v.set("one", for: "a")
            v.set("two", for: "b")
            #expect(v.get("a") == "one")
            v.set("", for: "a")
            #expect(v.get("a") == nil, "nothing is the same as gone")
            #expect(SecretVault(service: service, items: s).get("b") == "two", "still there next time")
            v.set(nil, for: "b")
            #expect(!s.exists(service, SecretVault.account), "nothing kept, nothing left behind")
        }

        /// macOS asks for a password each time a new build reads an item, so it's read once.
        @Test func testTheKeychainIsReadOnceWhileListyIsOpen() {
            let asked = Asked()
            let s = store([:], asked: asked)
            SecretVault(service: service, items: s).set("x", for: "canvasSession")
            asked.reads = 0
            let v = SecretVault(service: service, items: s)
            for _ in 0..<50 { _ = v.get("canvasSession") }
            _ = v.get("googleRefreshToken")
            #expect(asked.reads == 1)
        }

        @Test func testSeparateItemsAreBroughtTogetherOnce() {
            let asked = Asked()
            let s = store(["canvasSession": "cookies", "canvasFeedURL": "https://feed", "accessCode": "LISTY1-x"], asked: asked)
            let v = SecretVault(service: service, items: s)
            #expect(v.get("canvasSession") == "cookies")
            #expect(v.get("canvasFeedURL") == "https://feed")
            #expect(!s.exists(service, "canvasSession"))
            #expect(!s.exists(service, "canvasFeedURL"))
            #expect(s.exists(service, "accessCode"), "the old invite waits until you ask for it")
            asked.reads = 0
            #expect(SecretVault(service: service, items: s).get("canvasSession") == "cookies")
            #expect(asked.reads == 1)
        }

        @Test func testAnItemYouDontAllowStaysWhereItIs() {
            let asked = Asked()
            asked.refusing = ["canvasFeedURL"]
            let s = store(["canvasSession": "cookies", "canvasFeedURL": "https://feed"], asked: asked)
            let v = SecretVault(service: service, items: s)
            #expect(v.get("canvasSession") == "cookies")
            #expect(v.get("canvasFeedURL") == nil)
            #expect(s.exists(service, "canvasFeedURL"))
        }

        @Test func testDenyingOnceDoesntNagOrLoseAnything() {
            let asked = Asked()
            let s = store([:], asked: asked)
            SecretVault(service: service, items: s).set("cookies", for: "canvasSession")
            asked.refusing = [SecretVault.account]
            asked.reads = 0
            let v = SecretVault(service: service, items: s)
            for _ in 0..<10 { _ = v.get("canvasSession") }
            #expect(asked.reads == 1, "asked once, not on every sync")
            v.set(nil, for: "canvasSession")
            // Signing in to something else later, and allowing it this time: what was there is still there.
            asked.refusing = []
            v.set("token", for: "googleRefreshToken")
            let again = SecretVault(service: service, items: s)
            #expect(again.get("canvasSession") == "cookies")
            #expect(again.get("googleRefreshToken") == "token")
        }

        /// What "Delete everything" does: even sign-ins you didn't let Listy read are gone.
        @Test func testDeletingEverythingNeedsNoPermission() {
            let asked = Asked()
            let s = signedIn(asked)
            asked.refusing = [SecretVault.account]
            let v = SecretVault(service: service, items: s)
            #expect(v.get("canvasSession") == nil)
            v.erase()
            #expect(!s.exists(service, SecretVault.account))
            asked.refusing = []
            #expect(SecretVault(service: service, items: s).get("canvasSession") == nil)
        }

        @Test func testTestsNeverSeeYourKeychain() {
            #expect(Keychain.get(.canvasSession) == nil)
            #expect(!Keychain.hasSeparate(.accessCode))
        }

        // MARK: Read once Listy is open, while its window works

        @Test func testReadingWaitsForYourPasswordOffTheMainThread() async {
            let asked = Asked()
            let s = signedIn(asked)
            asked.question = DispatchSemaphore(value: 0)
            let vault = SecretVault(service: service, items: s)
            let signIns = SignIns(vault: vault, moment: 0.05)
            #expect(signIns.state == .closed)
            #expect(!signIns.ready)
            let opening = Task { await signIns.open() }
            let says = await soon { signIns.state == .asking }
            #expect(says, "it says so while macOS asks")
            #expect(!signIns.ready, "nothing typed meanwhile may replace what's in there")
            asked.answer()
            await opening.value
            #expect(signIns.state == .open)
            #expect(signIns.ready)
            #expect(!asked.onMain, "the window never freezes")
            #expect(asked.reads == 1)
            #expect(vault.get("canvasSession") == "cookies")
            #expect(asked.reads == 1, "and it isn't read again")
        }

        /// Most days macOS doesn't ask, and nothing flashes up.
        @Test func testAQuickReadSaysNothing() async {
            let signIns = SignIns(vault: SecretVault(service: service, items: signedIn(Asked())), moment: 30)
            var said: [SignIns.State] = []
            let watch = signIns.$state.sink { said.append($0) }
            await signIns.open()
            await signIns.open()
            watch.cancel()
            #expect(said == [.closed, .open])
        }

        /// A sync, a settings page and signing out can all want them at the same moment.
        @Test func testEveryoneWaitsForTheSameAnswer() async {
            let asked = Asked()
            let s = signedIn(asked)
            asked.question = DispatchSemaphore(value: 0)
            let signIns = SignIns(vault: SecretVault(service: service, items: s), moment: 0.02)
            let all = (0..<5).map { _ in Task { await signIns.open() } }
            let says = await soon { signIns.state == .asking }
            #expect(says)
            asked.answer()
            for t in all { await t.value }
            #expect(signIns.state == .open)
            #expect(asked.reads == 1, "one question")
        }

        @Test func testAfterDenyItAsksOnlyWhenYouSaySo() async {
            let asked = Asked()
            let s = signedIn(asked)
            asked.refusing = [SecretVault.account]
            let vault = SecretVault(service: service, items: s)
            let signIns = SignIns(vault: vault, moment: 30)
            await signIns.open()
            #expect(signIns.state == .refused)
            #expect(!signIns.ready)
            for _ in 0..<5 { await signIns.open() }
            #expect(vault.get("canvasSession") == nil)
            #expect(asked.reads == 1, "it doesn't nag")
            await signIns.askAgain()
            #expect(signIns.state == .refused, "you pressed Deny again")
            #expect(asked.reads == 2)
            asked.refusing = []
            await signIns.askAgain()
            #expect(signIns.state == .open)
            #expect(vault.get("canvasSession") == "cookies", "nothing was lost")
            await signIns.askAgain()
            #expect(asked.reads == 3, "nothing left to ask")
            #expect(!asked.onMain)
        }

        /// Signing in again after Deny: macOS asks once more first, so the other sign-ins stay.
        @Test func testKeepingSomethingNewAfterDeny() async {
            let asked = Asked()
            let s = signedIn(asked)
            asked.refusing = [SecretVault.account]
            let vault = SecretVault(service: service, items: s)
            let signIns = SignIns(vault: vault, moment: 30)
            await signIns.openToKeep()
            #expect(signIns.state == .refused)
            asked.refusing = []
            await signIns.openToKeep()
            #expect(signIns.state == .open)
            vault.set("token", for: "googleRefreshToken")
            #expect(asked.reads == 2)
            #expect(!asked.onMain, "keeping it asks nothing more")
            let next = SecretVault(service: service, items: s)
            #expect(next.get("canvasSession") == "cookies")
            #expect(next.get("googleRefreshToken") == "token")
        }

        /// Deny, and Deny again when something new is to be kept: what Listy can't read is never written over.
        @Test func testDenyingTwiceLosesNothing() {
            let asked = Asked()
            let s = signedIn(asked)
            asked.refusing = [SecretVault.account]
            let vault = SecretVault(service: service, items: s)
            #expect(vault.get("canvasSession") == nil)
            let kept = vault.set("token", for: "googleRefreshToken")
            #expect(!kept, "and it says it wasn't kept")
            #expect(asked.reads == 2, "asked once more first")
            _ = vault.get("canvasSession")
            #expect(asked.reads == 2, "it doesn't nag")
            #expect(s.exists(service, SecretVault.account))
            asked.refusing = []
            #expect(SecretVault(service: service, items: s).get("canvasSession") == "cookies", "nothing was lost")
            // Allowed after all: both are there.
            vault.set("token", for: "googleRefreshToken")
            let next = SecretVault(service: service, items: s)
            #expect(next.get("canvasSession") == "cookies")
            #expect(next.get("googleRefreshToken") == "token")
        }

        @Test func testDeletingEverythingLeavesThemOpen() async {
            let asked = Asked()
            let s = signedIn(asked)
            asked.refusing = [SecretVault.account]
            let signIns = SignIns(vault: SecretVault(service: service, items: s), moment: 30)
            await signIns.eraseAll()
            #expect(signIns.state == .open, "nothing's locked any more, so there's nothing to say")
            #expect(!s.exists(service, SecretVault.account))
        }

        @Test func testLoadingBringsAlongWhateverElseIsNeeded() async {
            let asked = Asked()
            let s = signedIn(asked)
            let read = Asked()
            let shared = await SecretVault(service: service, items: s).load { vault in
                read.onMain = Thread.isMainThread
                if vault.get("canvasSession") == "cookies" { read.reads += 1 }
            }
            #expect(shared)
            #expect(read.reads == 1, "with everything already there")
            #expect(!read.onMain)
            asked.refusing = [SecretVault.account]
            let denied = await SecretVault(service: service, items: s).load { _ in read.reads += 1 }
            #expect(!denied)
            #expect(read.reads == 1, "not after Deny")
        }

        // MARK: Nothing at launch

        /// macOS's password question would freeze the launch, so making these reads nothing. They show what was there
        /// last time until the sign-ins have been read.
        @Test func testNothingIsReadWhenListyOpens() {
            var c = Config()
            c.soundEffects = false
            c.googleGrantedScopes = [GoogleAuth.calendarReadScope]
            let settings = ConfigStore(demo: true, initial: c)
            Keychain.set("a=b", for: .canvasSession)
            defer {
                Keychain.set(nil, for: .canvasSession)
                Sounds.enabled = true
            }
            let google = GoogleAuth(config: settings), school = CanvasSession(store: settings)
            #expect(google.isConnected, "as it was last time")
            #expect(school.cookies == nil, "not read yet")
            #expect(school.state == .checking)
            #expect(!school.needsSignIn, "no \"Sign in\" flashing up")
            google.wake()
            school.wake()
            #expect(!google.isConnected, "its sign-in turned out to be gone")
            #expect(school.cookies == "a=b")
            #expect(school.state == .checking)
            #expect(!school.needsSignIn)
        }

        @Test func testSignedOutIsOnlySaidOnceItsKnown() {
            var c = Config()
            c.soundEffects = false
            let settings = ConfigStore(demo: true, initial: c)
            defer { Sounds.enabled = true }
            let google = GoogleAuth(config: settings), school = CanvasSession(store: settings)
            #expect(!google.isConnected)
            #expect(!school.needsSignIn)
            school.wake()
            #expect(school.state == .signedOut)
            #expect(school.needsSignIn)
            let reads = school.client() != nil
            #expect(!reads, "nothing to read AnimoSpace with")
        }

        // MARK: From Animo Deadlines

        /// Settings that forget whether the sign-ins were moved, thrown away afterwards.
        func withSettings(_ body: (UserDefaults) throws -> Void) throws {
            let name = "listy-vault-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: name))
            defer { defaults.removePersistentDomain(forName: name) }
            try body(defaults)
        }

        @Test func testEarlierSignInsAreMovedOnce() throws {
            try withSettings { defaults in
                let asked = Asked()
                let s = store([:], asked: asked)
                let old = LegacyMigration.oldKeychainService
                for (key, value) in ["canvasSession": "old cookies", "googleRefreshToken": "old token"] {
                    _ = s.write(Data(value.utf8), old, key)
                }
                let vault = SecretVault(service: service, items: s)
                vault.set("new token", for: "googleRefreshToken")
                LegacyMigration.signIns(into: vault, defaults: defaults)
                #expect(vault.get("canvasSession") == "old cookies")
                #expect(vault.get("googleRefreshToken") == "new token", "yours is never replaced")
                #expect(!s.exists(old, "canvasSession"), "moved, not copied")
                #expect(SecretVault(service: service, items: s).get("canvasSession") == "old cookies", "and kept")
                // The next time Listy opens there's nothing to ask about.
                vault.set(nil, for: "canvasSession")
                _ = s.write(Data("very old".utf8), old, "canvasSession")
                asked.reads = 0
                LegacyMigration.signIns(into: vault, defaults: defaults)
                #expect(asked.reads == 0)
                #expect(vault.get("canvasSession") == nil)
            }
        }

        @Test func testAnEarlierSignInYouDenyIsNotAskedAboutAgain() throws {
            try withSettings { defaults in
                let asked = Asked()
                asked.refusing = ["canvasSession"]
                let s = store([:], asked: asked)
                let old = LegacyMigration.oldKeychainService
                _ = s.write(Data("old cookies".utf8), old, "canvasSession")
                let vault = SecretVault(service: service, items: s)
                LegacyMigration.signIns(into: vault, defaults: defaults)
                #expect(vault.get("canvasSession") == nil)
                #expect(s.exists(old, "canvasSession"), "it stays where it is")
                asked.reads = 0
                LegacyMigration.signIns(into: vault, defaults: defaults)
                #expect(asked.reads == 0)
            }
        }
    }
}
