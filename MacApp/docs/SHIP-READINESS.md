# Mac Beats shipping scope — 1.56.0 / build 73

This Mac release adds Safari music playback and the YouTube Music browser lyric
panel through a local AppleEvents adapter. Setup requests Automation explicitly
and explains Safari’s separate JavaScript developer setting. It is not a Safari
Web Extension or native iPhone/iPad playback integration. See [Safari scope](SAFARI.md).

Music preferences now have four service choices with nested App / Safari /
Chrome route cards. Explicit routes are remembered and only preferred while
playing. Playback/source labels distinguish native apps and both browsers.

Lyric Mode’s app clock is above the lyric/art canvas; controls occupy a separate
foreground window. Lock-control style icons match Settings. Match style decodes
legacy clock preferences. Next/Previous uses a single guarded action followed
by actual player confirmation; duplicate requests coalesce. No new Chrome or
per-track permission is added.

See [validation](VALIDATION.md), [portable evidence](validation/mac-beats-1.56.json)
and [release notes](releases/mac-beats-1.56.md). Isolated frames/fixture transport
are separate from physical authenticated Lock Screen, Apple account and display
hardware checks. The system’s normal lock-screen clock is OS-owned; the app’s
Lyric Mode clock is the hierarchy covered by native composed checks.

The canonical project includes both Xcode projects. The working copy may also
contain explicitly exported private PersonalData; it is excluded from Git and
must be kept in a separate private transfer. Share the selected DMG with
friends. Permissions/browser sessions must be set up on each Mac. Only the
latest installer is retained.

This local app is ad hoc signed and not Apple-notarized. Intel compilation does
not establish Intel hardware behavior. The iPhone/iPad project is unchanged and
still requires native Xcode/device validation. See [releasing](RELEASING.md).
