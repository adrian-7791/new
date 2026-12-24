import ActivityKit
import SwiftUI

struct Values: Codable, Hashable {
    var coolant: Int?
    var oil: Int?
    var trans: Int?
    var battery: Double?
    var fuel: Int?
}

struct CarAttributes: ActivityAttributes {
    typealias ContentState = Values
}

// albastru sub prag, verde în plajă, roșu peste
func color(_ v: Int?, _ low: Int, _ high: Int) -> Color {
    guard let v else { return .gray }
    return v < low ? .blue : (v > high ? .red : .green)
}

struct Metric: Identifiable {
    let id, icon, text: String
    let color: Color?
}

extension Values {
    var metrics: [Metric] {
        func t(_ v: Int?) -> String { v.map { "\($0)°" } ?? "--" }
        return [
            Metric(id: "Apă", icon: "thermometer.medium", text: t(coolant), color: color(coolant, 80, 105)),
            Metric(id: "Baterie", icon: "minus.plus.batteryblock.fill", text: battery.map { String(format: "%.1fV", $0) } ?? "--", color: nil),
            Metric(id: "Ulei cutie", icon: "gearshape.fill", text: t(trans), color: color(trans, 75, 100)),
            Metric(id: "Ulei motor", icon: "drop.fill", text: t(oil), color: color(oil, 90, 115))
        ]
    }
}
