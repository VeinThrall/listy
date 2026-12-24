#!/bin/bash
# ─────────────────────────────────────────────────────────────────────────────
#  Listy installer — everything is inside this one file.
#
#  How to run it (macOS 14 Sonoma or later):
#    1. Open Terminal (press ⌘ Space, type Terminal, press Return).
#    2. Type  bash  and a space, drag this file into the Terminal window, press Return.
#
#  Run it again later to update the app or to remove it.
# ─────────────────────────────────────────────────────────────────────────────
set -uo pipefail

VERSION="__VERSION__"
APP_NAME="Listy"
# The app used to be called "Animo Deadlines". Updating replaces that copy, its Dock tile and its Desktop shortcut.
OLD_NAME="Animo Deadlines"
SELF="${BASH_SOURCE[0]}"
SOURCE_DIR="$HOME/Library/Application Support/Listy/Installer/source"

bold()  { printf "\n\033[1m%s\033[0m\n" "$1"; }
ok()    { printf "  \033[32m✓\033[0m %s\n" "$1"; }
# For unattended installs (and the release checks), answers can be given ahead of time:
#   LISTY_ANSWER_EXISTING=Update|Remove|Cancel   LISTY_ANSWER_SHORTCUTS="Dock and Desktop"|"Desktop only"|"No shortcuts"
#   LISTY_QUIET=1 skips the pop-up messages (they're printed in the window anyway).
alert() {
    [ "${LISTY_QUIET:-0}" = "1" ] && return 0
    osascript -e "display dialog \"$1\" buttons {\"OK\"} default button 1 with title \"$APP_NAME\"" >/dev/null 2>&1 || true
}
ask() {
    local preset="$1"
    if [ -n "$preset" ]; then echo "$preset"; return 0; fi
    osascript -e "button returned of (display dialog \"$2\" buttons {$3} default button $4 with title \"$APP_NAME\")" 2>/dev/null
}
fail()  { bold "Something went wrong."; echo "  $1"; alert "$1"; exit 1; }
quit_app() {
    # The app's program used to be called AnimoDeadlines: quit that too when updating from it.
    if pgrep -x AnimoDeadlines >/dev/null 2>&1; then
        pkill -TERM -x AnimoDeadlines >/dev/null 2>&1 || true
        for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x AnimoDeadlines >/dev/null 2>&1 || break; sleep 1; done
        pkill -KILL -x AnimoDeadlines >/dev/null 2>&1 || true
    fi
    if pgrep -x Listy >/dev/null 2>&1; then
        # Ask it to quit (SIGTERM, like Quit from the Dock), then wait up to 10 seconds.
        pkill -TERM -x Listy >/dev/null 2>&1 || true
        for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Listy >/dev/null 2>&1 || break; sleep 1; done
        pkill -KILL -x Listy >/dev/null 2>&1 || true
    fi
}
installed_app() {
    for d in "/Applications" "$HOME/Applications"; do
        [ -d "$d/$APP_NAME.app" ] && { echo "$d/$APP_NAME.app"; return 0; }
        [ -d "$d/$OLD_NAME.app" ] && { echo "$d/$OLD_NAME.app"; return 0; }
    done
    return 1
}
remove_old_app() {
    # The same app under its old name: take it away so only Listy is left. Your data and sign-ins are kept.
    local found=""
    for d in "/Applications" "$HOME/Applications"; do
        if [ -d "$d/$OLD_NAME.app" ]; then rm -rf "$d/$OLD_NAME.app"; found=1; fi
    done
    # Remember its shortcuts, so Listy gets the same ones.
    if [ -L "$HOME/Desktop/$OLD_NAME" ]; then rm -f "$HOME/Desktop/$OLD_NAME"; found=1; OLD_HAD_DESKTOP=1; fi
    if defaults read com.apple.dock persistent-apps 2>/dev/null | grep -q "/Animo%20Deadlines.app/"; then OLD_HAD_DOCK=1; fi
    remove_from_dock "Animo%20Deadlines.app"
    [ -n "$found" ] && ok "Replaced the old Animo Deadlines app (your tasks and settings are kept)"
    return 0
}

remove_from_dock() {
    # Rebuilds the Dock list without this app's tile (or the tile named in $1). Leaves every other tile as it was.
    local tile="${1:-Listy.app}"
    local plist="$HOME/Library/Preferences/com.apple.dock.plist"
    [ -f "$plist" ] || return 0
    defaults read com.apple.dock persistent-apps 2>/dev/null | grep -q "/$tile/" || return 0
    local n i url
    n="$(/usr/libexec/PlistBuddy -c "Print :persistent-apps" "$plist" 2>/dev/null | grep -c "tile-data" || true)"
    for ((i = n - 1; i >= 0; i--)); do
        url="$(/usr/libexec/PlistBuddy -c "Print :persistent-apps:$i:tile-data:file-data:_CFURLString" "$plist" 2>/dev/null || true)"
        case "$url" in */"$tile"/*) /usr/libexec/PlistBuddy -c "Delete :persistent-apps:$i" "$plist" >/dev/null 2>&1 ;; esac
    done
    killall cfprefsd >/dev/null 2>&1 || true
    killall Dock >/dev/null 2>&1 || true
}

uninstall() {
    bold "Removing ${APP_NAME}…"
    quit_app
    rm -rf "/Applications/$APP_NAME.app" "$HOME/Applications/$APP_NAME.app"
    [ -L "$HOME/Desktop/$APP_NAME" ] && rm -f "$HOME/Desktop/$APP_NAME"
    remove_from_dock
    remove_old_app
    rm -rf "$HOME/Library/Application Support/Listy" "$HOME/Library/Application Support/AnimoDeadlines"
    defaults delete local.listy.app >/dev/null 2>&1 || true
    defaults delete local.animodeadlines.app >/dev/null 2>&1 || true
    # What macOS keeps for Listy: its web cache, and the cookies and pages of the AnimoSpace sign-in window.
    rm -rf "$HOME/Library/Caches/local.listy.app" "$HOME/Library/WebKit/local.listy.app" \
        "$HOME/Library/HTTPStorages/local.listy.app" "$HOME/Library/HTTPStorages/local.listy.app.binarycookies"
    for item in sign-ins sign-ins-saving accessCode canvasSession canvasToken canvasFeedURL googleClientSecret googleRefreshToken googleICSURL; do
        security delete-generic-password -s "Listy" -a "$item" >/dev/null 2>&1 || true
        security delete-generic-password -s "AnimoDeadlines" -a "$item" >/dev/null 2>&1 || true
    done
    ok "Removed the app, its settings and everything it saved on this Mac."
    echo "  To also remove its Google access, visit myaccount.google.com/permissions."
    alert "$APP_NAME has been removed."
    exit 0
}

# Everything below runs from one function. Bash reads the whole function before starting it,
# so nothing the installer does while running (building, making the disk image) can disturb how the rest is read.
move_old_folder() {
    # Animo Deadlines kept its data in Application Support/AnimoDeadlines. Listy uses Application Support/Listy.
    local old="$HOME/Library/Application Support/AnimoDeadlines" new="$HOME/Library/Application Support/Listy"
    [ -d "$old" ] || return 0
    if [ ! -e "$new" ]; then
        mv "$old" "$new" && ok "Moved your saved tasks and notes over to Listy"
    else
        local f
        for f in "$old"/* "$old"/.[!.]*; do
            [ -e "$f" ] || continue
            [ -e "$new/$(basename "$f")" ] || mv "$f" "$new/"
        done
        rm -rf "$old/Installer"   # only an old build cache
        rmdir "$old" >/dev/null 2>&1 || true
    fi
    chmod 700 "$new" >/dev/null 2>&1 || true
}

main() {
    clear 2>/dev/null || true
    bold "$APP_NAME installer · version $VERSION"

    # Already installed? Offer to update or remove it.
    if existing="$(installed_app)"; then
        choice="$(ask "${LISTY_ANSWER_EXISTING:-}" "$APP_NAME is already installed. Update it to version $VERSION, or remove it? Updating keeps your settings and tasks." '"Cancel", "Remove", "Update"' '"Update"')"
        case "$choice" in
            Remove) uninstall ;;
            Update) ok "Updating the app in ${existing%/*}" ;;
            *) echo "  Nothing changed."; exit 0 ;;
        esac
    fi

    move_old_folder

    # 1. macOS 14 or later
    os="$(sw_vers -productVersion)"
    if [ "${os%%.*}" -lt 14 ]; then
        fail "$APP_NAME needs macOS 14 Sonoma or later. This Mac has macOS $os. Update it in System Settings → General → Software Update, then run this again."
    fi
    ok "macOS $os"

    # 2. Apple's free Command Line Tools, which build the app
    if ! xcode-select -p >/dev/null 2>&1 || ! xcrun --find swift >/dev/null 2>&1; then
        bold "Getting Apple's Command Line Tools (free, about 10 minutes)…"
        xcode-select --install >/dev/null 2>&1 || true
        alert "A window from Apple will ask to install the Command Line Tools. Click Install and wait for it to finish (about 10 minutes). Then run this installer again the same way."
        echo "  When Apple's installer finishes, run this file again."
        exit 0
    fi
    ok "Command Line Tools"

    # Swift 5.9 or later (Command Line Tools / Xcode 15 or later)
    swift_line="$(xcrun swift --version 2>&1 | head -1)"
    if echo "$swift_line" | grep -qi "license"; then
        fail "Xcode's license hasn't been accepted yet. Open Xcode once and click Agree (or run: sudo xcodebuild -license accept), then run this again."
    fi
    swift_ver="$(echo "$swift_line" | sed -nE 's/.*Swift version ([0-9]+)\.([0-9]+).*/\1 \2/p')"
    if [ -n "$swift_ver" ]; then
        set -- $swift_ver
        if [ "$1" -lt 5 ] || { [ "$1" -eq 5 ] && [ "$2" -lt 9 ]; }; then
            fail "This Mac's Swift is too old ($1.$2). Update the Command Line Tools in System Settings → General → Software Update (or install Xcode 15 or later), then run this again."
        fi
        ok "Swift $1.$2"
    fi

    # Room to build (about 1.5 GB while building)
    free_kb="$(df -Pk "$HOME" | awk 'NR==2 {print $4}')"
    if [ -n "$free_kb" ] && [ "$free_kb" -lt 1500000 ]; then
        fail "There isn't enough free space. Building needs about 1.5 GB free on this Mac. Free up some space and run this again."
    fi

    # 3. Unpack the app's source code from the end of this file
    bold "Unpacking…"
    mkdir -p "$SOURCE_DIR" || fail "Couldn't create $SOURCE_DIR."
    # Keep the previous build cache so updates are faster, but replace the source.
    find "$SOURCE_DIR" -mindepth 1 -maxdepth 1 ! -name .build -exec rm -rf {} + 2>/dev/null
    line="$(awk '/^__LISTY_PAYLOAD_BELOW__$/ { print NR + 1; exit 0 }' "$SELF")"
    [ -n "$line" ] || fail "This installer file looks incomplete. Download it again."
    tmp="$(mktemp -d)"
    tail -n +"$line" "$SELF" | tr -d '\r\n ' > "$tmp/payload.b64"
    { base64 --decode -i "$tmp/payload.b64" -o "$tmp/payload.tgz" 2>/dev/null \
      || base64 --decode < "$tmp/payload.b64" > "$tmp/payload.tgz" 2>/dev/null \
      || openssl base64 -d -A -in "$tmp/payload.b64" -out "$tmp/payload.tgz"; } \
      && tar -xzf "$tmp/payload.tgz" -C "$SOURCE_DIR" \
      || { rm -rf "$tmp"; fail "This installer file looks damaged. Download it again."; }
    rm -rf "$tmp"
    ok "Unpacked"

    # 4. Build
    bold "Building the app. The first time takes 3 to 5 minutes…"
    cd "$SOURCE_DIR" || fail "Couldn't open $SOURCE_DIR."
    chmod +x scripts/*.sh
    LOG="$SOURCE_DIR/build-log.txt"
    ./scripts/build-app.sh 2>&1 | tee "$LOG"
    status="${PIPESTATUS[0]}"
    if [ "$status" -ne 0 ] && [ -d .build ]; then
        # A build cache left by an older Swift or Command Line Tools can break the build. Start clean once.
        bold "Retrying with a clean build…"
        rm -rf .build
        ./scripts/build-app.sh 2>&1 | tee "$LOG"
        status="${PIPESTATUS[0]}"
    fi
    if [ "$status" -ne 0 ]; then
        # Pull out the real compiler errors (the last "error: Build failed" line is only a summary).
        errors="$(grep -E "error:" "$LOG" | grep -v "error: Build failed" | sed "s|$SOURCE_DIR/||g" | awk '!seen[$0]++' | head -30)"
        [ -n "$errors" ] || errors="$(tail -40 "$LOG")"
        { echo "Listy $VERSION build errors (macOS $os, $(xcrun swift --version 2>/dev/null | head -1))"; echo "$errors"; } > "$SOURCE_DIR/build-errors.txt"
        pbcopy < "$SOURCE_DIR/build-errors.txt" 2>/dev/null || true
        cp "$LOG" "$HOME/Desktop/Listy build log.txt" 2>/dev/null || true
        bold "The build stopped. These are the errors:"
        cat "$SOURCE_DIR/build-errors.txt"
        alert "The build stopped with an error. The error messages are already copied: paste them (⌘V) into your chat with Claude. The full log is on your Desktop as Listy build log.txt."
        exit 1
    fi
    ok "Built"

    # 5. Install
    bold "Putting it in Applications…"
    quit_app
    dest_dir="/Applications"
    if [ ! -w "$dest_dir" ]; then
        dest_dir="$HOME/Applications"
        mkdir -p "$dest_dir"
    fi
    dest="$dest_dir/$APP_NAME.app"
    remove_old_app
    rm -rf "$dest"
    cp -R "build/$APP_NAME.app" "$dest_dir/" || fail "Couldn't copy the app to $dest_dir."
    # Built on this Mac, so it doesn't need the downloaded-app warning.
    xattr -dr com.apple.quarantine "$dest" >/dev/null 2>&1 || true
    ok "Installed in $dest_dir"
    # Let Spotlight, Launchpad and "Open With" know about the app right away.
    LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    [ -x "$LSREG" ] && "$LSREG" -f "$dest" >/dev/null 2>&1 || true
    ok "Added to Launchpad and Spotlight"

    # 6. Shortcuts to open it
    add_to_dock() {
        local url="file://$(printf '%s' "$dest" | sed 's/ /%20/g')/"
        if defaults read com.apple.dock persistent-apps 2>/dev/null | grep -q "/Listy.app/"; then
            ok "Already in the Dock"
            return
        fi
        defaults write com.apple.dock persistent-apps -array-add \
            "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>$url</string><key>_CFURLStringType</key><integer>15</integer></dict></dict></dict>" \
            && killall Dock >/dev/null 2>&1 && ok "Added to the Dock" || echo "  Couldn't add it to the Dock. Drag it there from Applications instead."
    }
    add_to_desktop() {
        local link="$HOME/Desktop/$APP_NAME"
        if [ -e "$link" ] && [ ! -L "$link" ]; then
            echo "  Something named \"$APP_NAME\" is already on your Desktop, so no shortcut was added."
            return
        fi
        ln -sfn "$dest" "$link" && ok "Shortcut on your Desktop" || echo "  Couldn't add a Desktop shortcut."
    }
    if [ -z "${existing:-}" ]; then
        where="$(ask "${LISTY_ANSWER_SHORTCUTS:-}" "Where would you like shortcuts to open $APP_NAME? (It's always in Launchpad and Spotlight too.)" '"No shortcuts", "Desktop only", "Dock and Desktop"' '"Dock and Desktop"')"
        case "$where" in
            "Dock and Desktop") add_to_desktop; add_to_dock ;;
            "Desktop only") add_to_desktop ;;
            *) echo "  No shortcuts added. Find it in Launchpad or Applications." ;;
        esac
    else
        # Updating from Animo Deadlines: put Listy where the old shortcuts were.
        if [ -n "${OLD_HAD_DESKTOP:-}" ]; then add_to_desktop; fi
        if [ -n "${OLD_HAD_DOCK:-}" ]; then add_to_dock; fi
    fi

    # 7. A disk image (DMG) to copy the app to another Mac
    if ./scripts/make-dmg.sh >/dev/null 2>&1 && [ -f "build/Listy.dmg" ]; then
        cp -f "build/Listy.dmg" "$HOME/Desktop/Listy.dmg" 2>/dev/null \
            && ok "Saved Listy.dmg on your Desktop (for copying the app to another Mac)"
    else
        echo "  Skipped making the disk image. The app is installed and works without it."
    fi

    bold "Done! Opening ${APP_NAME}…"
    echo "  Next time, open it from your Dock, your Desktop shortcut, Launchpad or Spotlight (⌘ Space, type Listy)."
    open "$dest"
    echo "  The setup quiz starts now. You can close this window."
    exit 0
}

main "$@"
exit $?
__LISTY_PAYLOAD_BELOW__
