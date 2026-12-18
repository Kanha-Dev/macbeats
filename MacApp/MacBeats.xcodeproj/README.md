# Native Mac Beats Xcode project

Open this project with full Xcode that includes the macOS 26 SDK or later,
select the shared **Mac Beats**
scheme and **My Mac**, then Run. The product is `Mac Beats.app`; its executable
keeps the existing `VerciClone` name and `local.verciclone.app` bundle identity
so current settings and system consent remain associated with the app.

The project has real native Swift app and `VerciBridge` command-line targets.
The app target depends on the host target, embeds it in `Contents/MacOS`, bundles
the Chrome extension under `Contents/Resources/ChromeExtension`, and includes
the paint wallpapers and original icon. No script build phase, remote package,
precompiled development binary or desktop checkout is required. Keep the parent
folder's `Sources`, `Resources` and `Extension` alongside this project.

Both targets use **Sign to Run Locally** (ad hoc), Swift 5 language mode on a
Swift 6 toolchain and macOS 15+. Release uses standard Apple Silicon and Intel
architectures; Debug builds the active architecture. The app is unsandboxed,
matching the existing CLI build. This project does not add a developer team,
certificate, private entitlement or Apple notarization. Developer ID signing,
hardened-runtime configuration and notarization are separate distribution work.

For a new Mac, open the built app's Setup to prepare its local Chrome bridge and
grant the relevant Automation/audio permissions. Those permissions are granted
by the recipient Mac, not copied from the source project. The menu-bar agent
declaration is in the bundled Info.plist; actual close/background behavior is in
the source lifecycle policy.

The project was generated and its graph, resources, target membership and
configuration checked on a Mac with Command Line Tools. **It has not been built
by Xcode here**, because full Xcode is intentionally absent. The CLI build and
its installed app are separate runtime evidence. On a destination Xcode Mac, run these commands from the parent **MacApp/** folder:

```sh
xcodebuild -list -project MacBeats.xcodeproj
xcodebuild -project MacBeats.xcodeproj -scheme 'Mac Beats' -configuration Release -destination 'generic/platform=macOS' build
```

The source configuration check needs only macOS and Python, also from **MacApp/**:

```sh
python3 MacBeats.xcodeproj/Configuration/check-project.py
```

`scripts/generate-macos-project.py` deterministically rebuilds project metadata
from the source membership and the CLI build script's release plist. It is a
development tool, not an Xcode build phase. Run it only when intentionally
updating source membership/release configuration; it resets personal Xcode
signing changes. The original icon is checked in inside this project.

Made by  
github:kanha-dev
