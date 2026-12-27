import ActivityKit
import SwiftUI
import WidgetKit

@main
struct LyricsWidgetBundle: WidgetBundle {
    var body: some Widget { LyricsLiveActivity() }
}

struct LyricsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsAttributes.self) { context in
            LyricsCard(state: context.state)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    LyricsText(state: context.state, compact: false)
                }
            } compactLeading: {
                Image(systemName: "music.note")
            } compactTrailing: {
                Text(context.state.current).lineLimit(1).frame(maxWidth: 80)
            } minimal: {
                Image(systemName: "music.note")
            }
        }
        // CarPlay shows the "small" family.
        .supplementalActivityFamilies([.small])
    }
}

private struct LyricsCard: View {
    @Environment(\.activityFamily) private var family
    let state: LyricsAttributes.ContentState

    var body: some View {
        LyricsText(state: state, compact: family == .small)
            .padding(family == .small ? 8 : 16)
    }
}

private struct LyricsText: View {
    let state: LyricsAttributes.ContentState
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 2 : 6) {
            if !compact, !state.song.isEmpty {
                Text(state.song).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if state.isEstimated {
                Text("未同步・位置為估計").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Text(state.current)
                .font(compact ? .headline : .title2.bold())
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            if !state.next.isEmpty {
                Text(state.next)
                    .font(compact ? .caption : .body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
