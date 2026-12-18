# Mac Beats 1.53 — clearer playback and independent lights

The player now shows where its lyrics came from and how they are timed. Its
compact badge identifies the actual displayed provider and exact word,
estimated word, line or text-only timing, separately from Spotify, Music or
YouTube Music playback. Click it for mixed word counts, local/supplied Latin-letter
readings, catalog text differences and recording verification. These details stay
inside the player card; narrow cards use a compact icon.

Musical gaps now keep the completed sentence inactive for **four song seconds**
after its last cue ends, then show the style's music symbols. The next real cue
appears immediately. The rule covers native desktop, lock-screen, manual Lyric
Mode and previews, plus the YouTube Music overlay in bridge **0.4.5**. Untimed
text and pause/ad/stale retirement keep their existing behavior.

Lights gain an independent color source:

| Source | Result |
|---|---|
| Album artwork | Default; follows the current cover. |
| Mac wallpaper | Uses each monitor's own desktop image. |
| Lyric Mode wallpaper | Follows that display's resolved image or authored scene palette. |
| Custom | Keeps two chosen colors independently of lyric text. |

Missing or unreadable artwork uses the custom pigments with a clear explanation.
Wallpaper sampling uses bounded thumbnails off the main actor, with a 32-entry
cache, two worker slots and source-size limits. Existing light patterns and lyric
typefaces are unchanged.

Reopening the main app requests a normal window, leaving an old hidden
full-screen Space first and restoring AppKit's window controls. Closing the
editor still keeps Mac Beats in the menu bar; Quit Completely remains separate.

Apple Silicon and Intel builds pass, together with 238 source-badge checks,
49 light-color checks, 60 native lyric-gap checks and 78 browser checks. See
[validation](../VALIDATION.md) for installed observations and the limits of this
pass. Supplied word timestamps do not by themselves prove exact audio alignment.
The iPhone/iPad project is unchanged and still needs its first native Xcode and
physical-device validation. The local Mac build is not Apple-notarized.
