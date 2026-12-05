import Foundation
import Testing
@testable import FunesPhone

@MainActor @Suite struct InFlightWorkTests {
    @Test func settlesAtOnceWhenNothingIsInFlight() async {
        let work = InFlightWork()
        #expect(await work.settle(by: .now + .seconds(5)))
    }

    @Test func waitsForWorkInFlightToEnd() async {
        let work = InFlightWork()
        let gate = Gate()
        let running = Task { await work.track { await gate.pass() } }
        await gate.arrived()
        #expect(work.count == 1)
        let settling = Task { await work.settle(by: .now + .seconds(30)) }
        // Still waiting while the work is held.
        try? await Task.sleep(for: .milliseconds(50))
        gate.open()
        let start = ContinuousClock.now
        #expect(await settling.value)
        #expect(ContinuousClock.now - start < .seconds(5))
        await running.value
        #expect(work.count == 0)
    }

    @Test func countsNestedAndOverlappingWork() async {
        let work = InFlightWork()
        let gate = Gate()
        let first = Task { await work.track { await work.track { await gate.pass() } } }
        let second = Task { await work.track { await gate.pass() } }
        await gate.arrived(2)
        #expect(work.count == 3)
        gate.open()
        await first.value
        await second.value
        #expect(work.count == 0)
    }

    @Test func givesUpAtTheDeadline() async {
        let work = InFlightWork()
        let gate = Gate()
        let running = Task { await work.track { await gate.pass() } }
        await gate.arrived()
        let start = ContinuousClock.now
        #expect(await !work.settle(by: .now + .milliseconds(100)))
        #expect(ContinuousClock.now - start < .seconds(5))
        gate.open()
        await running.value
    }

    @Test func stopsWaitingWhenTheRefreshIsCancelled() async {
        let work = InFlightWork()
        let gate = Gate()
        let running = Task { await work.track { await gate.pass() } }
        await gate.arrived()
        let settling = Task { await work.settle(by: .now + .seconds(30)) }
        try? await Task.sleep(for: .milliseconds(50))
        let start = ContinuousClock.now
        settling.cancel()
        #expect(await !settling.value)
        #expect(ContinuousClock.now - start < .seconds(5))
        gate.open()
        await running.value
    }

    @Test func returnsTheWorksValue() async {
        let work = InFlightWork()
        #expect(await work.track { 7 } == 7)
        #expect(work.count == 0)
    }
}
