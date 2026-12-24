import WidgetKit
import SwiftUI
import ActivityKit

struct Card: View {
    let values: Values
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            ForEach(values.metrics) { m in
                HStack(spacing: 6) {
                    Image(systemName: m.icon)
                    Text(m.text).foregroundStyle(m.color ?? .white)
                }
                .font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
        .foregroundStyle(.white).padding(12)
    }
}

struct CarActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CarAttributes.self) { c in
            Card(values: c.state).activityBackgroundTint(.black)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) { Card(values: c.state) }
            } compactLeading: {
                Text(c.state.metrics[0].text)
            } compactTrailing: {
                Text(c.state.metrics[2].text)
            } minimal: {
                Image(systemName: "car.fill")
            }
        }
        .supplementalActivityFamilies([.small])
    }
}

@main
struct MonitorBundle: WidgetBundle {
    var body: some Widget { CarActivity() }
}
