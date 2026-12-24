# Used by scripts/build-app.sh and by listy-admin's build.sh (". scripts/swift-release.sh"): builds the Swift package in the
# current folder for release. UNIVERSAL=1 builds for both Apple silicon and Intel. Afterwards BIN_DIR is where it is.

# The newest SDK older than the Mac's own (for the case below), from the same SDKs folder.
older_sdk() {
    local dir current best="" bestv=0 s v
    dir="$(dirname "$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)")"
    current="$(xcrun --sdk macosx --show-sdk-version 2>/dev/null | cut -d. -f1)"
    [ -n "$current" ] || return 1
    for s in "$dir"/MacOSX[0-9]*.sdk; do
        [ -d "$s" ] || continue
        v="$(basename "$s" .sdk | sed 's/^MacOSX//' | cut -d. -f1)"
        case "$v" in ''|*[!0-9]*) continue ;; esac
        if [ "$v" -lt "$current" ] && [ "$v" -gt "$bestv" ]; then best="$s"; bestv="$v"; fi
    done
    [ -n "$best" ] && echo "$best"
}

build_release() {
    local flags=() log older
    if [ "${UNIVERSAL:-0}" = "1" ]; then flags=(--arch arm64 --arch x86_64); fi
    log="$(mktemp "${TMPDIR:-/tmp}/listy-build.XXXXXX")"
    echo "Building (release)… The first build takes a few minutes."
    if ! swift build -c release ${flags[@]+"${flags[@]}"} 2>&1 | tee "$log"; then
        # macOS 27's SDK builds SwiftUI's @State with a macro whose plugin comes only with Xcode, not with the free
        # Command Line Tools. Those tools still include the SDK before it, so build against that one instead.
        if ! grep -q "SwiftUIMacros" "$log"; then rm -f "$log"; return 1; fi
        rm -f "$log"
        if ! older="$(older_sdk)"; then
            echo ""
            echo "This Mac's newest SDK needs Xcode to build SwiftUI apps, and there's no older SDK beside it."
            echo "Install Xcode from the App Store, or install Listy from Listy.dmg instead."
            return 1
        fi
        echo ""
        echo "This Mac's newest SDK needs Xcode for SwiftUI. Building with $(basename "$older") instead…"
        export SDKROOT="$older"
        rm -rf .build
        swift build -c release ${flags[@]+"${flags[@]}"} || return 1
    fi
    rm -f "$log"
    BIN_DIR="$(swift build -c release ${flags[@]+"${flags[@]}"} --show-bin-path)"
}
