# Mac Beats 1.56

- Player controls stay above the lyric/art canvas. Lyric Mode’s app clock sits
  above artwork and below the controls; Settings preview uses the same order.
- Lock-screen style icons match the app’s style chooser.
- Automatic clock selection is now **Match style**; older saved choices remain
  readable.
- Music preferences use four service cards, followed by App / Safari / Chrome.
  Route choices are remembered, and paused favorites never block active music.
- Safari supports the three music websites through local Automation, including
  Mac Beats’ YouTube Music lyric panel, styles and Original/Latin controls.
  Setup includes its separate Safari permission/developer-setting steps.
- Previous/Next uses enabled, visible player controls or public Media Session
  handlers, confirms the result, and coalesces duplicate requests. No additional
  Chrome or per-track permission is required.

Mac app 1.56.0 / build 73; Chrome bridge 0.4.8. See
[Safari setup](../SAFARI.md) and [validation](../VALIDATION.md) for the verified
scope. Safari AppleEvents is macOS-only; this does not add native iOS playback
capture. The local installer remains ad hoc signed and not Apple-notarized.
