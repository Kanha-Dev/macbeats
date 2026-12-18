# Releasing Mac Beats

The local builder produces ad hoc signed, non-notarized test distributions.
See [current shipping evidence](SHIP-READINESS.md) for the selected installer,
version and validation scope. Hardened runtime remains off, and no valid
Developer ID identity is installed on this Mac. These local checks do not
establish public-release readiness.

The working source folder may contain a separate **private transfer** in
PersonalData; that folder is excluded from Git and must be transferred
separately. Share the installer with testers; keep any complete backup private.
Chrome still requires the documented Developer mode / Load unpacked setup on
each Mac.

For a local build, use `zsh scripts/build-app.sh`, then the checks in
[VALIDATION.md](VALIDATION.md). The current CLI builder and packager always sign
ad hoc; the Xcode generator also resets signing and hardened-runtime settings
to the local defaults. A Developer ID workflow is not implemented by changing a
single current command-line option. Do not run the current packager after
release signing, because it replaces signatures with ad hoc signatures.

For a public release, prepare a separate frozen staging copy and complete these
steps using [Apple's notarization requirements](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution):

1. Install your Developer ID Application certificate **and private key** in the
   signing Mac's Keychain. Configure a notarytool Keychain profile locally; keep
   passwords and keys out of source, command logs and transfer archives. The
   Command Line Tools on this Mac already contain notarytool and stapler.
2. Finish architecture assembly and stripping before signing. Sign VerciBridge
   first, then the app, using the same Developer ID identity, secure timestamps
   and hardened runtime (`--options runtime --timestamp`).
3. Give the main app `com.apple.security.automation.apple-events = true` for its
   Spotify/Music Apple Events. This is required by [Apple's entitlement
   documentation](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.automation.apple-events).
   The native messaging host does not send Apple Events and needs no such grant.
4. Retest the hardened app's actual music controls, Chrome bridge, local audio
   analysis, renderer and secure lock-screen integration. The current ad hoc
   results do not validate a hardened build. Keep NSAudioCaptureUsageDescription
   for [system audio taps](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps).
   Whether this tap-only aggregate needs the hardened [Audio Input entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.device.audio-input)
   remains unverified; test that path rather than inventing microphone, JIT or
   library-validation exceptions.
5. Sign the final disk image and submit the distribution using notarytool and
   the local Keychain profile. Require an Accepted result and inspect its log.
   Staple and validate the ticket as described in [Apple's custom workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow).
   Test offline copy-out/first launch; ensure the distributed ticket covers the
   copied app as well as its container. Recompute final hashes after stapling.
6. Verify the final copied-out app, not only a developer-installed copy:

```sh
codesign --verify --deep --strict '/path/to/Copied Mac Beats.app'
codesign -dv --verbose=4 '/path/to/Copied Mac Beats.app'
xcrun stapler validate '/path/to/final.dmg'
spctl --assess --type execute --verbose=4 '/path/to/Copied Mac Beats.app'
```

A public release needs a Developer ID authority/team, hardened runtime and a
secure timestamp in the signature, accepted notarization, valid tickets and a
successful Gatekeeper assessment. A strict ad hoc signature check alone is
insufficient. Preserve signing/notary logs and final checksums with the release.
Full Xcode builds, Intel hardware and physical multi-monitor validation remain
separate from the current configuration checks and cross-compilation evidence.
The lock-screen path dynamically loads private SkyLight APIs and requires
compatibility checks on every supported macOS release.
