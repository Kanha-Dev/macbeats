import AppKit

/// The menu-bar process owns playback independently of its editor windows.
/// Only app-authored commands enter background mode. System termination remains
/// a normal termination, with no daemon, relaunch hook or global quit veto.
@MainActor final class MacBeatsApplicationLifecycle {
    enum Editor: Hashable { case studio, setup }
    private struct EditorWindow {
        let isVisible: () -> Bool
        let dismiss: () -> Void
    }
    private var editors: [Editor: EditorWindow] = [:]
    private let activate: @MainActor (NSApplication.ActivationPolicy) -> Void
    private let terminate: @MainActor () -> Void

    init(activate: @escaping @MainActor (NSApplication.ActivationPolicy) -> Void = { _ = NSApp.setActivationPolicy($0) },
         terminate: @escaping @MainActor () -> Void = { NSApp.terminate(nil) }) {
        self.activate = activate; self.terminate = terminate
    }

    func hasEditor(_ editor: Editor) -> Bool { editors[editor] != nil }

    /// Register only an editor that has actually been created. A background
    /// launch never needs to construct the settings/preview view hierarchy.
    func register(_ editor: Editor, isVisible: @escaping () -> Bool, dismiss: @escaping () -> Void) {
        editors[editor] = EditorWindow(isVisible: isVisible, dismiss: dismiss)
    }

    func present(_ editor: Editor, show: () -> Void) {
        precondition(hasEditor(editor), "Register an editor before presenting it")
        activate(.regular)
        show()
    }

    func runInBackground() {
        // Never call NSApp.hide(): it would also hide the lyrics and lighting
        // windows that this mode is explicitly intended to keep working.
        for editor in editors.values { editor.dismiss() }
        activate(.accessory)
    }

    /// Called after an editor closes, after AppKit has updated window state.
    func editorVisibilityChanged() {
        activate(editors.values.contains(where: { $0.isVisible() }) ? .regular : .accessory)
    }

    func quitCompletely() { terminate() }
}
