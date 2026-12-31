# Putting tasks aside and bringing them back, and the lists behind the counter.
start --demo-page orders
back() { hand press --by "~$1" --role button "Bring it back"; }
try 36 "Not for me" menu "Data Privacy Notice form" "Not for me"
try 36 "it leaves the rail" gone "~Data Privacy Notice form, due"
try 54 "the held list opens" hand press "~held: see them"
sleep 1; shot list-held
try 36 "it's on that list, not for you" there "~Not for you"
try 36 "bring it back" back "Data Privacy Notice form"
sleep 0.6; hand press "Close"; sleep 0.8
try 36 "it's on the rail again" there "~Data Privacy Notice form"

hand press --by "~Business Case Analysis" --role menubutton "More"; sleep 0.7; hand tree | grep MenuItem; shot hold-menu; hand key esc; sleep 0.4
try 35 "Hold until" menu "Business Case Analysis" "Hold until" "~ · "
sleep 1
try 35 "it leaves the rail" gone "~Business Case Analysis"
hand press "~held: see them"; sleep 1
try 35 "the list says until when" there "~On hold until"
back "Business Case Analysis"; sleep 0.6; hand press "Close"; sleep 0.8
try 35 "it's back" there "~Business Case Analysis"

try 54 "the finished list opens" hand press "~done: see them"
sleep 1; shot list-done
try 38 "a finished task is brought back" hand press "Bring it back"
sleep 0.8; hand press "Close"
