# A color of yours behind the pages, in the look that fits it and in the one that doesn't: pictures, to see whether the small
# gray words on the cards can be read.
for both in "light green" "light midnight" "light slate" "light sand" "light ocean" "light sunset" "dark midnight" "dark sand" "black sand" "black blush"; do
    look="${both% *}"; color="${both#* }"
    for page in today prep; do
        start --demo-page "$page" --demo-appearance "$look" --demo-background "$color"
        sleep 1; shot "back-${look}-${color}-${page}" 1600
    done
    try 60 "${color} in ${look}" alive
done
