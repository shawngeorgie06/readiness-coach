import XCTest
@testable import ReadinessCoach

final class PosterMotionTests: XCTestCase {
    func testStickerSlapsOnTooBigAndTiltedThenSettlesAtFourDegrees() {
        let start = PosterMotion.slap(0)
        XCTAssertEqual(start.opacity, 0)
        XCTAssertGreaterThan(start.scale, 1)
        XCTAssertLessThan(start.degrees, -4)

        let overshoot = PosterMotion.slap(0.45)
        XCTAssertLessThan(overshoot.scale, 1, "squashes past its size as it lands")
        XCTAssertGreaterThan(overshoot.degrees, 4, "and swings past its tilt")

        XCTAssertEqual(PosterMotion.slap(1), PosterMotion.restingPose)
        XCTAssertEqual(PosterMotion.restingPose.degrees, 4)
        XCTAssertEqual(PosterMotion.slap(2), PosterMotion.restingPose, "clamps past the end")
    }

    func testSlapMovesSmoothlyBetweenKeyframes() {
        var previous = PosterMotion.slap(0)
        for step in 1...100 {
            let pose = PosterMotion.slap(Double(step) / 100)
            XCTAssertLessThan(abs(pose.scale - previous.scale), 0.12, "no jump at \(step)%")
            XCTAssertLessThan(abs(pose.degrees - previous.degrees), 3, "no jump at \(step)%")
            previous = pose
        }
    }

    func testBarsRiseLeftToRightAndAreAllUpWhenTheChartFinishes() {
        let count = 28
        let early = (0..<count).map { PosterMotion.barRise(0.25, index: $0, count: count) }
        XCTAssertEqual(early, early.sorted(by: >), "left bars lead")
        XCTAssertGreaterThan(early[0], early[count - 1])
        XCTAssertEqual(PosterMotion.barRise(0, index: 0, count: count), 0)
        for index in 0..<count {
            XCTAssertEqual(PosterMotion.barRise(1, index: index, count: count), 1, accuracy: 0.0001)
        }
        XCTAssertEqual(PosterMotion.barRise(1, index: 0, count: 1), 1, accuracy: 0.0001)
    }

    func testLineDrawsAfterTheBarsStartAndFinishesWithTheChart() {
        XCTAssertEqual(PosterMotion.lineDraw(0.3), 0, "waits for the bars")
        XCTAssertGreaterThan(PosterMotion.lineDraw(0.7), 0)
        XCTAssertEqual(PosterMotion.lineDraw(1), 1, accuracy: 0.0001)
        XCTAssertEqual(PosterMotion.endPop(1), 1, accuracy: 0.0001)
        XCTAssertEqual(PosterMotion.endPop(0.5), 0, "the end dot waits for the line")
    }

    func testLineStaysHiddenUntilTheLastBarIsUp() {
        let count = 28
        for step in 0...1000 {
            let progress = Double(step) / 1000
            if PosterMotion.barRise(progress, index: count - 1, count: count) < 1 {
                XCTAssertEqual(PosterMotion.lineDraw(progress), 0, "line drawing at \(progress) before the last bar is up")
            }
        }
    }

    func testALineWithoutBarsStartsSoonAndFinishesInsideTheChart() {
        XCTAssertGreaterThan(PosterMotion.lineDraw(0.3, start: PosterMotion.lineOnlyStart), 0)
        XCTAssertEqual(PosterMotion.lineDraw(1, start: PosterMotion.lineOnlyStart), 1, accuracy: 0.0001)
        XCTAssertEqual(PosterMotion.endPop(1, lineStart: PosterMotion.lineOnlyStart), 1, accuracy: 0.0001)
    }

    func testTodayLineWaitsForSleepWhenReadinessArrivesFirst() {
        let history = [ReadinessPoint(date: "2026-12-02", readiness: 70, decision: .maintain,
                                      sleepScore: 70, recoveryScore: 70, loadScore: 70, calibrating: false)]
        let trend = TodayTrend(endingOn: "2026-12-03", history: history, sleep: nil, today: "2026-12-03")
        let sleepPending = TodayTrendBlock.State(history: (true, true, false), sleep: (false, false, false))
        XCTAssertFalse(TodayTrendBlock.lineCanEnter(trend: trend, state: sleepPending))

        let sleepLoaded = TodayTrendBlock.State(history: (true, true, false), sleep: (true, true, false))
        XCTAssertTrue(TodayTrendBlock.lineCanEnter(trend: trend, state: sleepLoaded))

        let sleepFailed = TodayTrendBlock.State(history: (true, true, false), sleep: (false, false, true))
        XCTAssertTrue(TodayTrendBlock.lineCanEnter(trend: trend, state: sleepFailed), "a failed sleep load doesn't hold the line back")
    }

    func testEndDotOvershootsAsItLands() {
        let peak = stride(from: 0.0, through: 1.0, by: 0.01).map(PosterMotion.backOut).max() ?? 0
        XCTAssertGreaterThan(peak, 1)
        XCTAssertLessThan(peak, 1.15)
    }

    func testHeadlineSweepFinishesInsideTheEntrance() {
        XCTAssertLessThanOrEqual(PosterMotion.sweepDelay + PosterMotion.sweepDuration, PosterMotion.headlineDuration)
    }
}
