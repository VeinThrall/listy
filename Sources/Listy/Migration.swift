import Foundation

/// Listy used to be called Animo Deadlines, with its own hidden names: a settings file, a data folder and a Keychain
/// entry. The first time Listy opens, it brings all of that over, so your tasks, notes, settings and sign-ins carry on.
/// It runs once, only on this Mac, and does nothing on a Mac that never had Animo Deadlines.
enum LegacyMigration {
    static let oldBundleID = "local.animodeadlines.app"
    static let oldFolderName = "AnimoDeadlines"
    static let oldKeychainService = "AnimoDeadlines"
    static let doneKey = "movedFromAnimoDeadlines"
    static let signInsKey = "movedSignInsFromAnimoDeadlines"

    static func run() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }
        settings(defaults)
        let base = Storage.applicationSupport.deletingLastPathComponent()
        moveFolder(from: base.appendingPathComponent(oldFolderName, isDirectory: true), to: Storage.applicationSupport)
        // (Sign-ins follow once Listy is open: macOS may ask about them. See SignIns.)
        defaults.set(true, forKey: doneKey)
    }

    /// Settings: anything the old app saved that Listy doesn't have yet.
    static func settings(_ d: UserDefaults) {
        guard let me = Bundle.main.bundleIdentifier, me != oldBundleID,
              let old = d.persistentDomain(forName: oldBundleID), !old.isEmpty else { return }
        d.setPersistentDomain(merged(old: old, into: d.persistentDomain(forName: me) ?? [:]), forName: me)
    }

    static func merged(old: [String: Any], into mine: [String: Any]) -> [String: Any] {
        var out = mine
        for (k, v) in old where out[k] == nil { out[k] = v }
        return out
    }

    /// The data folder: renamed if Listy has none yet; otherwise only the files Listy doesn't have are moved.
    /// Returns how many items were moved.
    @discardableResult
    static func moveFolder(from old: URL, to new: URL, fm: FileManager = .default) -> Int {
        guard old.standardizedFileURL != new.standardizedFileURL, fm.fileExists(atPath: old.path) else { return 0 }
        var moved = 0
        if !fm.fileExists(atPath: new.path) {
            try? fm.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? fm.moveItem(at: old, to: new)) != nil { moved = 1 }
        } else {
            for name in (try? fm.contentsOfDirectory(atPath: old.path)) ?? [] {
                let dst = new.appendingPathComponent(name)
                if !fm.fileExists(atPath: dst.path), (try? fm.moveItem(at: old.appendingPathComponent(name), to: dst)) != nil { moved += 1 }
            }
            if ((try? fm.contentsOfDirectory(atPath: old.path)) ?? []).isEmpty { try? fm.removeItem(at: old) }
        }
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: new.path)
        return moved
    }

    /// Sign-ins: moved from the old Keychain entry to Listy's. macOS may ask once to allow it, so never on the main
    /// thread. (Looking whether there are any never makes it ask.) Only once: press Deny and it won't ask at every start.
    static func signIns(into vault: SecretVault, defaults: UserDefaults = .standard) {
        // (Sample data has nothing to move, and mustn't say it was done.)
        guard !Demo.isOn, !defaults.bool(forKey: signInsKey) else { return }
        var kept = true
        for key in SecretKey.allCases where vault.items.exists(oldKeychainService, key.rawValue) && vault.get(key.rawValue) == nil {
            guard case .value(let d) = vault.items.read(oldKeychainService, key.rawValue),
                  let s = String(data: d, encoding: .utf8), !s.isEmpty else { continue }
            // (The old one goes only once the new one is there.)
            if vault.set(s, for: key.rawValue) {
                vault.items.delete(oldKeychainService, key.rawValue)
            } else {
                kept = false
            }
        }
        if kept { defaults.set(true, forKey: signInsKey) }
    }
}
