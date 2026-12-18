# Mac Beats shared lyric core

Portable Foundation lyric and playback models for the iPhone/iPad prototype and
its Mac preview. Deployment targets are iOS17 and macOS15. No Mac UI, Chrome
snapshot reader, native Apple Events, private lock-screen code or audio capture
is included.

The five files under `Sources/MacBeatsCore/Generated/` are a pinned portable
snapshot of the Mac lyric engine. `SourceManifest.json` verifies this included
snapshot; its legacy source paths/generator name record provenance and are not
standalone build dependencies. It does not promise parity with the latest Mac app. In particular,
newer Mac-only provider and Romanized-reading changes have not been ported here,
apart from the narrow cache-retention fix recorded below.
Review and port desktop changes deliberately, then update the snapshot hashes
and repeat the portable and native iOS checks. Do not overwrite these files
merely to make them match the current desktop sources. From `iPhoneApp`, run
`bash Tools/check-core.sh` and `python3 Tools/check-project.py` to verify the
included files and behavior. The core has no runtime dependency on MacApp.

The 6 November 2026 cache-retention port bounds successful timelines to 16 and
negative results to 128. Both fresh saves and cold disk-cache adoption use the
same bound. Existing lifetimes remain 120 seconds for Automatic estimates,
300 seconds for misses and 14 days for authored timelines. `SourceManifest.json`
records the original provider hash, reviewed Mac reference hash and new portable
hash. This change does not add desktop provider features or establish a native
iOS build. The portable runner exercises actual lookup, save, disk reload and
expiry paths through an intercepted HTTP session.

`MobileLyricEngine.lookup` uses the existing exact-first Automatic policy with
no native YouTube lyric evidence. It does not add Musixmatch Richsync or direct
AMLL platform-ID discovery. The caller must provide an app-sandbox cache URL.
`parseImport` is pure: it parses user files or original fixtures without writing
anything, and preserves source-versus-estimated word flags. Supplied timestamps
are not a promise of measured acoustic accuracy.

`MobilePlaybackState` advances only a fresh sampled clock using receiver
monotonic time. Paused positions stay frozen; stale samples return no position.
`MobileLyricSession` rejects wrong connection IDs, old sequence numbers and late
lyric results from another recording. A seek is a new sample, not an animation
through incorrect words. Adapters must obtain actual service playback data;
these types do not grant access to other iOS apps or background execution.

Run `bash Tools/check-core.sh` from the iPhoneApp folder. The standalone
runner works with Command Line Tools without XCTest. It validates the package,
clock/session/parser/selection checks and the desktop's existing mocked lyric
fixtures against the generated sources. These checks do not compile an iOS app,
simulate Live Activities or validate physical-device behavior.
