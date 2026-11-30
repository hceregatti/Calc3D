import Testing
@testable import Calc3DiOS

struct KeyboardNavigationTests {
    @Test func nextMovesForwardAndClosesAfterLast() {
        #expect(KeyboardNavigator.target(current: 0, count: 3, step: 1) == 1)
        #expect(KeyboardNavigator.target(current: 1, count: 3, step: 1) == 2)
        #expect(KeyboardNavigator.target(current: 2, count: 3, step: 1) == nil)
    }

    @Test func previousMovesBackAndStopsAtFirst() {
        #expect(KeyboardNavigator.target(current: 2, count: 3, step: -1) == 1)
        #expect(KeyboardNavigator.target(current: 0, count: 3, step: -1) == nil)
    }

    @Test func noCurrentFieldStartsAtTheEdges() {
        #expect(KeyboardNavigator.target(current: nil, count: 3, step: 1) == 0)
        #expect(KeyboardNavigator.target(current: nil, count: 3, step: -1) == 2)
        #expect(KeyboardNavigator.target(current: nil, count: 0, step: 1) == nil)
    }

    @Test func fieldsAreOrderedTopToBottomThenLeftToRight() {
        let frames: [(y: Double, x: Double)] = [(300, 10), (100, 200), (100, 10), (200, 10)]
        #expect(KeyboardNavigator.readingOrder(frames) == [2, 1, 3, 0])
    }
}
