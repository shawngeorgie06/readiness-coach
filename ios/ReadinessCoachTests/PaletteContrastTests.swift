import XCTest
import SwiftUI
import UIKit
@testable import ReadinessCoach

final class PaletteContrastTests: XCTestCase {
    private func luminance(_ color: Color, style: UIUserInterfaceStyle) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        let resolved = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        XCTAssertTrue(resolved.getRed(&r, green: &g, blue: &b, alpha: &a))
        let linear = [r, g, b].map { value -> Double in
            let component = Double(value)
            return component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        return linear[0] * 0.2126 + linear[1] * 0.7152 + linear[2] * 0.0722
    }

    private func contrast(_ first: Color, _ second: Color, style: UIUserInterfaceStyle = .light) -> Double {
        let values = [luminance(first, style: style), luminance(second, style: style)].sorted()
        return (values[1] + 0.05) / (values[0] + 0.05)
    }

    func testPaperAndInkAdaptToAppearance() {
        XCTAssertGreaterThan(luminance(Poster.paper, style: .light), luminance(Poster.ink, style: .light))
        XCTAssertLessThan(luminance(Poster.paper, style: .dark), luminance(Poster.ink, style: .dark))
    }

    func testTextMeetsAAOnEveryPosterSurface() {
        for style: UIUserInterfaceStyle in [.light, .dark] {
            for surface in [Palette.canvas, Palette.surface, Palette.surfaceHi] {
                for text in [Palette.textPrimary, Palette.textSecondary, Palette.textTertiary] {
                    XCTAssertGreaterThanOrEqual(contrast(text, surface, style: style), 4.5)
                }
            }
        }
    }

    func testProminentActionLabelHasContrast() {
        for style: UIUserInterfaceStyle in [.light, .dark] {
            for (label, fill) in [
                (Poster.onTomato, Poster.tomato), (Poster.onCobalt, Poster.cobalt),
                (Poster.paper, Palette.danger), (Poster.paper, Palette.accent),
            ] {
                XCTAssertGreaterThanOrEqual(contrast(label, fill, style: style), 4.5)
            }
            for band in [ScoreBand.mid, .low] {
                XCTAssertGreaterThanOrEqual(contrast(band.numeralColor, Poster.paper, style: style), 4.5)
            }
        }
    }

    func testPillarMarksHaveContrastAgainstSurface() {
        for style: UIUserInterfaceStyle in [.light, .dark] {
            for pillar in Pillar.allCases {
                for surface in [Palette.surface, Palette.surfaceHi] {
                    XCTAssertGreaterThanOrEqual(contrast(pillar.color, surface, style: style), 3)
                }
            }
        }
    }

    func testDarkSleepStageMarksHaveContrast() {
        for stage in SleepStage.allCases {
            for surface in [Palette.surface, Palette.surfaceHi] {
                XCTAssertGreaterThanOrEqual(contrast(stage.color, surface, style: .dark), 3)
            }
        }
    }

    func testSleepPillTextHasAAContrastAgainstItsTintedFill() {
        // .sleep fill is 14% of the mark hue over Palette.surface.
        let fill = Color(hex: 0xE0DEEF)
        XCTAssertGreaterThanOrEqual(contrast(Pill("Sleep", tone: .sleep).textColor, fill), 4.5)
    }

    func testPillarNavigationMatchesItsDestination() {
        XCTAssertEqual(AppTab(.recovery), .recovery)
        XCTAssertEqual(AppTab(.sleep), .sleep)
        XCTAssertEqual(AppTab(.load), .train)
    }
}
