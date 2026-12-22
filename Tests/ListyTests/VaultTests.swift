import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Sign-ins and keys, kept in one Keychain item. A pretend Keychain here, never yours.
    @MainActor
    struct VaultTests {
        let service = "listy-tests"

        /// A pretend Keychain that counts how often it's asked, and can refuse.
        final class Asked: @unchecked Sendable {
            var reads = 0
            var refusing: Set<String> = []
        }

        func store(_ items: [String: String] = [:], asked: Asked = Asked()) -> KeychainStore {
            let inner = KeychainStore.memory(items, service: service)
            return KeychainStore(exists: inner.exists, read: { s, a in
                asked.reads += 1
                return asked.refusing.contains(a) ? .refused : inner.read(s, a)
            }, write: inner.write, delete: inner.delete)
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

        @Test func testTestsNeverSeeYourKeychain() {
            #expect(Keychain.get(.canvasSession) == nil)
            #expect(!Keychain.hasSeparate(.accessCode))
        }
    }
}
