# Mac Beats 1.40 — high refresh and final artwork

Display-linked animation, the final Blue Lock/Superman artwork, richer complementary wallpapers and an Original paint collection.

## High refresh

The old animation paths used fixed 30/60 Hz timers. Active visuals now use Apple’s public screen display link and request 120 Hz on a supported 120 Hz screen. Faster fixed-rate displays use a compatible divisor at least 120 Hz (144→144, 165→165, 240→120); slower displays keep their own available rate. Each monitor adapts independently. Physics and transition durations remain based on elapsed time. Closing/pausing/retiring a view stops its visual work.

The music player and lyric provider retain their separate source cadence. Word animation samples the existing timing at display cadence; this preserves the selected source’s exact/estimated timing label. macOS can vary actual frame delivery with power, thermal and display policy; a request is not a guarantee that every GPU/compositor frame meets its budget. See Apple’s [screen display link](https://developer.apple.com/documentation/appkit/nsscreen/displaylink(target:selector:)) and [frame-rate preference](https://developer.apple.com/documentation/quartzcore/cadisplaylink/preferredframeraterange) documentation.

## Selected artwork

- **Blue Lock:** Fracture, with scattered pieces and layered rotation.
- **Superman / Punk Rocker:** Original Hope, with a visibly red left cape.

Both now have one final artwork. Their previous alternatives and selectors are removed. Text font and layout stay intact.

![Final native artwork](../assets/refresh-art-1.40/final-artwork.png)

## Richer wallpapers

All 51 environments remain available. Additional architectural fittings, window recesses, stadium/catwalk detail, material grain, fabric relief and environmental layers extend the foreground. They avoid repeating its balls, webs, puzzles, characters and seals; protected lyric, clock and player areas remain quiet.

![Blue Lock complementary environments](../assets/refresh-art-1.40/blue-lock-wallpapers.png)
![Superman complementary environments](../assets/refresh-art-1.40/superman-wallpapers.png)

References informed original native vector artwork; no downloaded artwork or runtime network dependency was added. The [reference study](../assets/refresh-art-1.40/wallpaper-reference-study.json) links the architect, museum, science and conservation sources.

## Original paints

The older paint wallpapers were preserved. **Lock Screen → Lyric Mode → Wallpapers → Original paints** opens all 14 image canvases together. The **Original** collection is also available under All wallpapers. These PNGs are byte-identical to the previous builds. Category matching, custom images/folders and per-display preferences remain available.

## Build and verification

The final app walkthrough also caught and fixed a stale Live preview: missing or expired lyrics now clear old text and artwork instead of leaving them behind the waiting message. Valid paused lyrics stay visible. The fix passed 663 native checks across all 17 styles; the final validation covers all 76 canonical groups using the full run and affected-group reruns.

The Mac CLI build and native project configuration are validated separately. Full native Xcode, Intel hardware and physical multi-monitor verification remain separate tests. Local DMGs are ad hoc signed and are not Apple-notarized. See [validation](../VALIDATION.md) and [shipping scope](../SHIP-READINESS.md) for the final checks.

Made by  
github:kanha-dev
