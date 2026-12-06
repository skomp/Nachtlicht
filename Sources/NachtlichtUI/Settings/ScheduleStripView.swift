import NachtlichtCore
import SwiftUI

/// Today's schedule as one bar: each moment coloured as white looks on screen then, fades as
/// gradients, a line for now, an hour axis, and a sentence saying what is on screen.
struct ScheduleStripView: View {
    let model: AppModel
    @Environment(\.locale) private var locale

    var body: some View {
        // The now line moves once a minute; edits redraw at once because the view reads the model.
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            content(now: model.clock())
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let calendar = model.calendar
        let config = model.state.config
        let dayStart = calendar.startOfDay(for: now)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        let length = dayEnd.timeIntervalSince(dayStart)
        let timing = StripTimingCache.timing(on: now, schedule: config.schedule, calendar: calendar)
        let stops = timing.map {
            let g = gains(for: $0.adjustment(in: config.schedule), floor: config.safetyFloor)
            return Gradient.Stop(color: Color(red: g.r, green: g.g, blue: g.b), location: $0.fraction)
        }
        let nowFraction = min(max(now.timeIntervalSince(dayStart) / length, 0), 1)
        let target = Schedule.target(at: now, schedule: config.schedule, calendar: calendar)
        let status = model.status
        let starts = Schedule.profileStarts(on: now, schedule: config.schedule, calendar: calendar)

        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing))
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(.secondary.opacity(0.5), lineWidth: 1)
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: 3, height: geo.size.height + 6)
                        .offset(x: geo.size.width * nowFraction - 1.5)
                }
            }
            .frame(height: 22)
            .accessibilityElement()
            .accessibilityLabel(stripAccessibilityLabel(starts: starts, calendar: calendar, locale: locale))

            GeometryReader { geo in
                ForEach([0, 6, 12, 18, 24], id: \.self) { hour in
                    let instant = calendar.date(byAdding: .hour, value: hour, to: dayStart) ?? dayStart
                    let x = geo.size.width * min(instant.timeIntervalSince(dayStart) / length, 1)
                    // A GeometryReader ignores alignment guides, so each label gets a fixed-width
                    // box anchored at its hour: 00 by its left edge, 24 by its right, the rest centred.
                    let box: CGFloat = 28
                    let anchor: CGFloat = hour == 0 ? 0 : hour == 24 ? 1 : 0.5
                    Text(String(format: "%02d", hour))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .frame(width: box, alignment: hour == 0 ? .leading : hour == 24 ? .trailing : .center)
                        .offset(x: x - box * anchor)
                }
            }
            .frame(height: 12)
            .accessibilityHidden(true)

            HStack(alignment: .firstTextBaseline) {
                Text(stripSentence(status: status, schedule: target, calendar: calendar, locale: locale))
                    .font(.callout)
                Spacer()
                if case .override = status {
                    Button("Resume schedule") { model.send(.resumeSchedule) }
                        .accessibilityLabel("Resume schedule")
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// Pinned to the bottom of Settings > Schedule while a preview runs, counting down each second.
/// Filled with the accent colour and carrying a draining bar, so it reads as temporary at a glance.
struct PreviewBanner: View {
    let model: AppModel
    let kind: ProfileKind
    let endsAt: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let remaining = max(0, endsAt.timeIntervalSince(model.clock()))
            let left = Int(remaining.rounded(.up))
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "eye.fill")
                        .font(.title3)
                        .accessibilityHidden(true)
                    Text(previewBannerText(kind, secondsLeft: left))
                        .font(.callout.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Stop preview") { model.endPreview() }
                        .buttonStyle(.borderedProminent)
                        .tint(.white)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityLabel("Stop preview")
                }
                // Time left, draining from full to empty.
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.3))
                        Capsule().fill(.white)
                            .frame(width: geo.size.width * min(remaining / AppModel.previewDuration, 1))
                            .animation(.linear(duration: 1), value: left)
                    }
                }
                .frame(height: 4)
                .accessibilityHidden(true)
            }
            .foregroundStyle(.white)
            .padding(12)
            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 8))
        }
        // It appears away from the slider being moved, so tell VoiceOver users once.
        .onAppear {
            AccessibilityNotification.Announcement("Previewing \(kind.title)").post()
        }
    }
}
