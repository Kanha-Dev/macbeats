# Cleanup record — 1.56

Only the canonical macbeats project folder is maintained. It contains both Xcode
projects, the selected 1.56 Universal2 installer and explicitly exported private
PersonalData. There is no second Complete folder or transfer ZIP. Old installers,
compiler caches and detailed temporary renders are excluded. Maintained tests,
source, fonts, wallpapers, user settings and imports are preserved.

# Cleanup record — 1.45

The complete 1.44 project and installed app were byte-verified before changes in
`Mac Beats Archives/2026-11-08-lyric-continuity-1.45/`. Build caches, old selected
installer/private ZIP, rejected shader experiment and detailed validation stay
outside this transferable tree. Maintained rest/motion/album/wave regressions
travel with source. The root retains MacApp, iPhoneApp and README only; the
selected installer and both Xcode projects are included. No user assets, paints,
imports, category choices or unrelated preferences were removed.

# Cleanup record — 1.44

The complete 1.43 source and installed app were backed up before editing in
`Mac Beats Archives/2026-11-08-naruto-layout-1.44/`. The prior selected installer,
private transfer, test renders, original failed fixture output and build caches
are archived outside this project. Only the selected 1.44 installer remains in
Release. New maintained Naruto/focus checks and the strengthened immersive
fixture travel with the source. PersonalData was freshly exported and verified;
no user imports or wallpapers were deleted. UI-test style/player preferences
were restored without replacing unrelated current preferences.

# Historical cleanup record — 1.43

The complete 1.42 project and installed app were copied before the rollback; source hashes and signature checks were retained in `Mac Beats Archives/2026-11-08-setup-rollback-1.43/`. The 1.41 base is retained independently. Only the selected installer is kept in the transferable Release folder. Build output, regression renders and previous installers stay in the archive. No saved preferences, imports, wallpapers or user data were removed.

# Cleanup record — 1.42

The complete 1.41 source and installed app were backed up before this update in `Mac Beats Archives/2026-11-08-new-mac-1.42/`. Build output, focused evidence and the previous selected installer remain there. The transferable root still contains only README, MacApp and iPhoneApp. No user imports, artwork, wallpapers or saved preferences were removed.

## Previous 1.41 cleanup

The complete 500-file 1.40 project and 51-file installed app were copied and
SHA-256 verified before editing. Backups, rejected experiments, benchmark work,
compiler output and detailed audits are outside the transferable source tree in
`Mac Beats Archives/2026-11-08-lyric-mode-performance-1.41/`.

The root contains README, MacApp and iPhoneApp. Both native Xcode projects,
maintained tests, required resources, provenance and developer instructions are
retained. All 23 runtime resource files are used; the 14 paint images remain
byte-identical. No arbitrary cache, import, wallpaper or Library data was
deleted. The old launcher backups remain separate from active app data.

The CLI app bundle now excludes the icon compiler's unused input folder, saving
480,613 bytes and 10 files. The installer removes that same known generated
folder from older merged bundles. It preserves runtime resources and settings.

Eleven old development tests, preview fixtures and a README were archived from
the installed extension folder. The 12 production extension files remain
byte-identical to the app's packaged source; none referenced the archived files.
The maintained project still includes its tests.

An inactive, user-owned 1.16 copy in `/Applications` was backed up as a ZIP with
all 32 bundle files read back and hashed, then removed from that location. The
current 1.41 app in `~/Applications` remains intact. The old copy is recoverable
from the dated audit archive.

Runtime cleanup is tied to ownership: unused raster buffers retire after GPU
readers finish, fully retired Lyric Mode views release owned artwork, hidden or
paused previews stop sampling, and the Chrome host drains temporary objects per
message. The procedural fallback cache is lazy and bounded to two images.

Original now lives inside Style Wallpapers. Imported-folder filtering and
untagging remain scoped to their category. Profile sharing and independent
display settings retain their existing meanings. Browser controls use a bounded
acknowledged queue without an idle polling timer.

The DMG contains the app and installation guide. The complete source transfer
also contains explicitly exported PersonalData and must stay private. Browser
profiles, account tokens, system permission grants, audio, caches and playback
snapshots are excluded from that migration export.
