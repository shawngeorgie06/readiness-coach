import SwiftUI
import UIKit
import Charts

func nearestDate(_ target: Date?, in dates: [Date]) -> Date? {
    guard let target else { return nil }
    return dates.min(by: {
        abs($0.timeIntervalSince(target)) < abs($1.timeIntervalSince(target))
    })
}

enum ChartStyle {
    static let smooth: InterpolationMethod = .catmullRom
}
