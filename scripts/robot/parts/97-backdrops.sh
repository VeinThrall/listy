# A color of yours behind the pages, in the look that fits it and in the one that doesn't: pictures, to see whether the small
# gray words on the cards can be read. (Only with "motion" in front: GitHub's Macs have nothing see-through otherwise.)
for both in "light green" "light midnight" "light slate" "light sand" "light ocean" "light sunset" "dark midnight" "dark sand" "dark ocean" "black sand" "black blush"; do
    look="${both% *}"; color="${both#* }"
    for page in today calendar; do
        start --demo-page "$page" --demo-appearance "$look" --demo-background "$color"
        try 60 "${color} in ${look}: its window is up (${page})" there "Pages" 15
        sleep 1; shot "back-${look}-${color}-${page}" 1600
    done
done
