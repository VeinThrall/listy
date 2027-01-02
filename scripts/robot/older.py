# What a Listy from before 22 December 2026 (build 70) left on a Mac, with a term's worth of tasks in it: its files, in the folder
# named first, and its settings, printed as the hex that `defaults write … -data` takes.
import datetime as d, json, os, sys

folder = sys.argv[1]
now = d.datetime.now(d.timezone.utc).replace(microsecond=0)
iso = lambda t: t.strftime("%Y-%m-%dT%H:%M:%SZ")
day = lambda n, h=8: (now + d.timedelta(days=n)).replace(hour=h, minute=0, second=0)
def write(name, value): json.dump(value, open(os.path.join(folder, name), "w"), indent=2, ensure_ascii=False)

tasks = [{"id": f"manual:old-{i}", "title": f"Reading {i} – “Ñandú” & café", "course": "FDNACCT", "kind": "Assignment",
          "due": iso(day(i - 10)), "allDay": i % 3 == 0} for i in range(30)]
tasks += [
    {"id": "manual:weekly", "title": "Robot weekly quiz", "kind": "Quiz", "due": iso(day(-70)), "allDay": False, "repeatRule": "weekly"},
    {"id": "manual:undated", "title": "Robot someday", "kind": "To-do", "due": iso(now), "allDay": False, "noDueDate": True},
    {"id": "manual:pinned", "title": "Robot pinned essay", "kind": "Assignment", "due": iso(day(1)), "allDay": False, "note": "Two pages",
     "board": {"x": 0.3, "y": 0.5, "paper": 0xFFF1B8, "tilt": 1.8}},
]
write("manual-tasks.json", tasks)
write("completed.json", [{"id": f"canvas:assignment:{i}", "title": f"Canvas work {i}", "course": "GEMATMW", "due": iso(day(-i // 4)),
                          "completedAt": iso(day(-i // 4, 6))} for i in range(300)]
      + [{"id": "manual:old-9", "title": "Reading 9", "due": iso(day(-1)), "completedAt": iso(day(-1, 7))}])
write("tickets.json", {"steps": {"manual:pinned": [{"id": "s1", "text": "Robot outline", "done": True}, {"id": "s2", "text": "Robot draft", "done": False}]},
                       "held": {"canvas:quiz:4": iso(day(3))}, "voided": {"canvas:quiz:5": iso(day(-3))},
                       "cooked": [{"key": "canvas:quiz:4", "day": iso(day(-1)), "minutes": 50}],
                       "notes": {"manual:pinned": "Robot words on it"},
                       "spike": [{"id": "canvas:assignment:1", "title": "Canvas work 1", "course": "GEMATMW", "kind": "Assignment", "at": iso(day(-1)), "angle": 3.5}],
                       "burned": 12})
look = {"paper": 0xFFF1B8, "font": "handwritten", "size": 14, "tilt": -1.5, "pattern": "lines", "tape": True}
write("notes.json", [{"id": "N1", "content": "upNext", "text": "", "style": look, "onDesktop": True, "frame": {"x": 40, "y": 300, "width": 240, "height": 240}},
                     {"id": "N2", "content": "text", "text": "Robot locker code\nsecond floor", "style": look, "onDesktop": True}])
write("receipt.json", {"current": [{"id": "r1", "at": iso(now), "text": "Robot walk", "minutes": 30}], "started": iso(now), "nextNumber": 8,
                       "loose": [{"id": "t1", "number": 7, "started": iso(day(-1)), "printed": iso(day(-1)), "x": 300, "y": 200,
                                  "lines": [{"id": "r0", "at": iso(day(-1)), "text": "Robot laundry", "cents": 12000}]}]})
write("sources-cache.json", {"saved": iso(now), "dated": [
    {"id": f"canvas:assignment:{900 + i}", "source": "canvas", "title": f"Canvas later {i}", "start": iso(day(i)), "allDay": False, "kind": "Assignment",
     "done": False, "writable": False, "undated": False, "webURL": "https://dlsu.instructure.com/x"} for i in range(40)]})

station = lambda i, n, c, k, last=False: {"id": i, "name": n, "color": c, "keywords": k, "catchAll": last}
settings = {"timeZoneID": "Asia/Manila", "refreshMinutes": 30, "daysAhead": 60, "daysBack": 21, "onboardingDone": True, "appearance": "dark",
            "backgroundID": "none", "backgroundImageName": "", "backgroundDim": 0.25, "overviewRange": "term",
            "termStart": (day(-60) - d.datetime(2001, 1, 1, tzinfo=d.timezone.utc)).total_seconds(),
            "termEnd": (day(45) - d.datetime(2001, 1, 1, tzinfo=d.timezone.utc)).total_seconds(),
            "keepInMenuBar": True, "hideDockIcon": False, "reminderLead": "both", "soundEffects": False, "soundVolume": 0.4, "school": "dlsu",
            "stations": [station("lab", "Robot lab", 0xD7ECE7, ["lab"]), station("quiz", "Quiz", 0xDDE7F4, ["quiz"]), station("other", "Other", 0xE9E5F2, [], True)],
            "reportDay": "sunday", "dailyReport": False, "dailyReportMinute": 1200, "examHeadsUpDays": 5, "examHeadsUpMinute": 540, "cookMinutes": 25,
            "dataLocation": "thisMac", "notesOnDesktop": True, "taskNoteLook": "ticket", "taskNotesOnDesktop": True, "deskView": "both", "deskAsked": True,
            "deskNoteCount": 4, "deskDoneSpike": True, "deskPrinter": True, "tasksView": "both", "tasksViewAsked": True, "hiddenCourses": ["GEMATMW"],
            "knownCourses": ["GEMATMW", "FDNACCT"], "autoPrep": True, "canvasEnabled": True, "canvasMode": "signIn", "canvasBaseURL": "https://dlsu.instructure.com",
            "classroomEnabled": True, "googleClientID": "x", "googleGrantedScopes": ["a"], "gmailEnabled": True, "gmailMax": 40, "googleCalendarEnabled": True,
            "googleCalendarIDs": ["primary"], "appleEnabled": False, "appleCalendarIDs": [], "appleWriteEnabled": False}
print(json.dumps(settings).encode().hex())
