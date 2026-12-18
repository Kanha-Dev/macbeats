import Foundation

/// Preference bindings finish their input transaction before presentation work
/// runs. Nested settings writes share one following run-loop turn.
@MainActor final class CoalescedMainRefresh {
    private let action: () -> Void
    private var generation = 0
    private var scheduled = false
    private(set) var requests = 0
    private(set) var executions = 0

    init(_ action: @escaping () -> Void) { self.action = action }

    func request() {
        requests += 1
        guard !scheduled else { return }
        scheduled = true
        let expected = generation
        DispatchQueue.main.async { [weak self] in
            guard let self, self.generation == expected else { return }
            self.scheduled = false
            self.executions += 1
            self.action()
        }
    }

    func cancel() {
        generation += 1
        scheduled = false
    }
}
