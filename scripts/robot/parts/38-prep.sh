# Exam Prep and the Report.
start --demo-page prep
shot prep
try 65 "a pack for each quiz and exam" there "~Final Exam"
try 65 "the midterm's pack" hand press --role button "~Midterm Exam"
sleep 0.8
try 66 "what it covers" there "~Modules 1 to 4"
hand press --role button "~Quiz 4: Ratio Analysis"; sleep 0.8
try 66 "the quiz's recordings, with where they are" there "~youtube"
try 67 "Save the prep sheet" hand press "Save the prep sheet"
try 67 "it's saved, and can be shown" there "Show in Finder"
sheet="$(find "$(getconf DARWIN_USER_TEMP_DIR)ListyDemo-$PID/Prep packs" -name 'Prep sheet*' 2>/dev/null | head -1)"
try 67 "the sheet is in its folder" test -s "$sheet"
head -40 "$sheet"
shot prep-saved

start --demo-page report
shot report
try 69 "today's slip" there "Today"
before="$(hand value "~Business Case Analysis")"
for week in "School week" "Whole week" "Week ahead"; do hand names "$week" | head -1; done
hand tree | grep -iE 'radio|segment' | head
