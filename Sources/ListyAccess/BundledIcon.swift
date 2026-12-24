import AppKit

/// The app's own icon, read from the file inside the app (Listy and Listy Admin both show it above their sign-in).
///
/// `NSApp.applicationIconImage` looks simpler, but it asks macOS's icon service and waits for the answer. On macOS 26 that
/// answer can stay away while the first window is being made, and Listy froze before anything came up.
public enum BundledIcon {
    @MainActor public static let image: NSImage? = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
        .flatMap { NSImage(contentsOf: $0) }
}
