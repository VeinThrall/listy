# A new ticket on the desktop's rail, asked for from Listy's own window: what you throw away is gone, and what you leave is kept,
# once. (Put away, the keyboard goes back to the window. The rail hears that as a click elsewhere, which keeps what you wrote.)
. "$HERE/desk.sh"
r="Listy rail"
onrail() { hand names "~$1, due" --in "$r" 2>/dev/null | grep -c .; }
anywhere() { hand names "~$1" 2>/dev/null | grep -c .; }
begin() {
    local was; was="$(events "blank ticket")"
    hand menu "File" "New Note on Your Desktop" || return 1
    for _ in $(seq 1 20); do [ "$(events "blank ticket")" -gt "$was" ] && break; sleep 0.25; done
    sleep 0.8; [ -z "$1" ] || hand type "$1"; sleep 0.5
}
others; menus; start --demo-page tasks --demo-desk --demo-desk-view rail || return 1
try U10 "the rail is up" up "$r"
hand front; sleep 1
try U10 "a new ticket, thrown away with Esc" begin "Wash the red car tomorrow 9am"
shot newticket-written; hand key esc; sleep 1.5; shot newticket-esc
try U10 "isn't on the rail" is "$(onrail "Wash the red car")" 0
try U10 "nor in the window" is "$(anywhere "Wash the red car")" 0
try U10 "another, put back with its ✕" begin "Paint the blue door tomorrow 9am"
try U10 "✕" hand click --in "$r" --role button "Put it back"; sleep 1.5
try U10 "isn't on the rail either" is "$(anywhere "Paint the blue door")" 0
try U10 "one that's added with Return" begin "Feed the grey cat tomorrow 8am"
hand key return; sleep 1.5
try U10 "is on the rail once" is "$(onrail "Feed the grey cat")" 1
try U10 "one that's left with a click on the window" begin "Call the green shop tomorrow 8am"
hand clickat 1000 130; sleep 1.5; shot newticket-left
try U10 "is on the rail once too" is "$(onrail "Call the green shop")" 1
try U10 "Listy keeps running" alive
