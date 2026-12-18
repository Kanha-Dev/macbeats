import Foundation

@main struct RefreshChecks {
    @MainActor static func main() async {
        var count = 0
        var executing = false
        var reentered = false
        var scheduler: CoalescedMainRefresh!
        scheduler = CoalescedMainRefresh {
            if executing { reentered = true }
            executing = true
            count += 1
            if count == 1 { scheduler.request() }
            executing = false
        }
        for _ in 0..<1_000 { scheduler.request() }
        precondition(count == 0, "Preference writes must not synchronously do presentation work")
        for _ in 0..<10 { await Task.yield() }
        precondition(count == 2 && scheduler.executions == 2 && !reentered,
                     "Burst and nested writes must coalesce without reentering input callbacks")
        scheduler.request()
        scheduler.cancel()
        for _ in 0..<10 { await Task.yield() }
        precondition(count == 2, "Cancelled pending work must not run")
        scheduler.request()
        for _ in 0..<10 { await Task.yield() }
        precondition(count == 3, "Scheduler must accept a new lifecycle after cancellation")
        print("PASS coalesced preference refresh: 1000 writes, deferred input, nested changes, cancellation and restart")
    }
}
