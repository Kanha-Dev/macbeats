# Safari connection

This Mac release uses a local AppleEvents adapter. It requires no extension,
full Xcode, web server, account token or browser-history access. It is separate
from Chrome’s extension/native-message host.

1. Open Safari and play a song on music.youtube.com, open.spotify.com or
   music.apple.com. Safari’s site/autoplay policy still applies.
2. In Mac Beats → Settings → Music apps → Safari, click Allow and approve the
   macOS Automation request. Setup supplies the same action and instructions.
3. In Safari → Settings → Advanced, show features for web developers. Enable
   **Allow JavaScript from Apple Events** from Develop / Developer Settings,
   depending on Safari version.
4. Choose Safari under the preferred service, or leave Automatic selected.

The JavaScript setting also applies to other applications you separately allow
to automate Safari. Passive detection never requests Automation or enables this
setting. Denied/unavailable access is shown in Setup. Apple documents the
separate permission in [Safari Developer Settings](https://developer.apple.com/documentation/safari-developer-tools/developer-settings).

The adapter enumerates current tab URLs only to identify supported HTTPS music
origins. It reads song details and the real media clock from those pages; no
unrelated page contents/history are processed or stored. At most eight windows,
64 tabs per window and 12 music pages are considered per poll. A serial worker
polls at 2 Hz, and native visual clocks interpolate independently. Commands pin
the process, tab locator, page UUID, song ID and adapter session; moved/closed
or changed tabs fail closed. Next/Previous run once and wait for observation,
with a bounded acknowledgement deadline and no non-idempotent retry.

Safari receives the selected YouTube Music timeline through its own bounded
page bridge. Native YouTube lyrics and preference requests have separate files
from Chrome. Source ranking, source timing labels, romanization and the
two-second final-word hold are shared. Playback from Spotify/Apple Music web
uses the same Mac overlays; their pages do not receive an in-tab lyric panel.

## Other Apple devices and public distribution

This adapter is **macOS-only**. iPhone/iPad do not expose Safari AppleEvents or
another native music app’s current media clock. Their existing native project
is unchanged by this release.

A packaged Safari Web Extension is the longer-term cross-device browser route.
Apple requires a Safari extension/native handler and appropriate sandbox/shared
container configuration, with platform differences in native messaging; see
[app/JavaScript messaging](https://developer.apple.com/documentation/safariservices/messaging-between-the-app-and-javascript-in-a-safari-web-extension).
It still reads supported browser pages rather than native YouTube Music.

Normal extension distribution needs the Apple Developer signing/distribution
workflow; see [distribution](https://developer.apple.com/documentation/safariservices/distributing-your-safari-web-extension).
Temporary/unsigned Safari developer loading has lifecycle restrictions and is
not equivalent to shipping a working native bridge; see
[running an extension](https://developer.apple.com/documentation/safariservices/running-your-safari-web-extension).

## Installed verification

On the development Mac, the approved Safari Automation/developer settings and
YouTube Music playback were exercised in Safari 27.2: native Next, Pause and
Previous; native YouTube lyric text; exact/estimated source labels; the browser
mode/style/Original–Latin switches; and a real seek all responded. The test tab
was closed afterward and Chrome’s paused song/preferences were preserved.
Spotify/Apple Music account playback and physical Safari audio beats remain
separate unverified hardware/account checks. New Macs need their own approvals.
