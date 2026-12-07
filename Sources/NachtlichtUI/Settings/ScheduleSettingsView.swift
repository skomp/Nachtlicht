import AppKit
import NachtlichtCore
import SwiftUI

/// The anchor types the picker offers.
enum AnchorChoice: String, CaseIterable, Hashable {
    case sunrise, sunset, time, bedtime, wake

    var title: String {
        switch self {
        case .sunrise: "Sunrise"
        case .sunset: "Sunset"
        case .time: "Time"
        case .bedtime: "Bedtime"
        case .wake: "Wake time"
        }
    }

    init(_ anchor: NachtlichtCore.Anchor) {
        switch anchor {
        case .sunrise: self = .sunrise
        case .sunset: self = .sunset
        case .clock: self = .time
        case .bedtime: self = .bedtime
        case .wake: self = .wake
        }
    }
}

extension NachtlichtCore.Anchor {
    /// The offset in minutes, or nil for a fixed time.
    var offsetMinutes: Int? {
        switch self {
        case .sunrise(let o), .sunset(let o), .bedtime(let o), .wake(let o): o
        case .clock: nil
        }
    }
}

/// The anchor after the picker changes to `choice`. A type with an offset keeps the current offset
/// (0 when coming from Time). Time starts at `resolvedStart`, rounded to 5 minutes.
func anchor(switchingTo choice: AnchorChoice, from current: NachtlichtCore.Anchor, resolvedStart: Date?, calendar: Calendar) -> NachtlichtCore.Anchor {
    let offset = current.offsetMinutes ?? 0
    switch choice {
    case .sunrise: return .sunrise(offsetMinutes: offset)
    case .sunset: return .sunset(offsetMinutes: offset)
    case .bedtime: return .bedtime(offsetMinutes: offset)
    case .wake: return .wake(offsetMinutes: offset)
    case .time:
        if case .clock = current { return current }
        guard let resolvedStart else { return .clock(TimeOfDay(hour: 12, minute: 0)) }
        let c = calendar.dateComponents([.hour, .minute], from: resolvedStart)
        let total = min(((c.hour ?? 0) * 60 + (c.minute ?? 0) + 2) / 5 * 5, 23 * 60 + 55)
        return .clock(TimeOfDay(hour: total / 60, minute: total % 60))
    }
}

/// The last row of a schedule tab: the look the popover's faders show, rounded like the faders.
func onScreenNowText(_ a: DisplayAdjustment) -> String {
    "On screen now: \(Int(a.kelvin.rounded())) K · \(Int((a.brightness * 100).rounded())) % · "
        + "\(Int((a.deepRed * 100).rounded())) %"
}

/// A schedule tab's title: the phase, marked while it is "now" or previewed. The segmented control
/// shows text only, so the marker is text.
func scheduleTabTitle(_ kind: ProfileKind, now: ProfileKind, previewing: ProfileKind?) -> String {
    let title = profileHeader(kind, previewing: previewing)
    return kind == now ? title + " · now" : title
}

/// Whether two looks read the same on the faders: kelvin, brightness percent and deep-red percent,
/// each rounded. "Use current settings" is disabled when it would change nothing visible.
func sameAtDisplayedPrecision(_ a: DisplayAdjustment, _ b: DisplayAdjustment) -> Bool {
    a.kelvin.rounded() == b.kelvin.rounded()
        && (a.brightness * 100).rounded() == (b.brightness * 100).rounded()
        && (a.deepRed * 100).rounded() == (b.deepRed * 100).rounded()
}

struct ScheduleSettingsView: View {
    let model: AppModel
    @Environment(\.locale) private var locale
    /// The selected tab; set to the phase that is "now" when the view appears. Not saved.
    @State private var selectedTab: ProfileKind = .day

    /// How far the segmented control reaches down onto the phase card: about half its height, so it
    /// sits on the card's top edge like a tab view's control on its box border.
    private static let tabOverlap: CGFloat = 18

    private var schedule: ScheduleConfig { model.state.config.schedule }

    var body: some View {
        let now = max(model.lastEvaluated, model.clock())  // reads lastEvaluated so "today" refreshes
        let starts = Schedule.profileStarts(on: now, schedule: schedule, calendar: model.calendar)
        Form {
            Section {
                ScheduleStripView(model: model)
            } header: {
                Text("Today's schedule")
                    .font(.system(size: NSFont.systemFontSize + 2, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
            }
            Section {
                DatePicker(
                    "Bedtime",
                    selection: timeBinding(get: { schedule.bedtime }, set: { model.send(.setBedtime($0)) }),
                    displayedComponents: .hourAndMinute
                )
                .accessibilityLabel("Bedtime")
                DatePicker(
                    "Wake time",
                    selection: timeBinding(get: { schedule.wake }, set: { model.send(.setWake($0)) }),
                    displayedComponents: .hourAndMinute
                )
                .accessibilityLabel("Wake time")
            } footer: {
                Text(
                    "Moving a slider of the profile on screen changes it directly. "
                        + "Other profiles are shown for a few seconds, then the screen goes back.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                profileRows(selectedTab, starts: starts, now: now)
            } header: {
                let nowKind = model.nowProfile
                Picker("Profile", selection: $selectedTab) {
                    ForEach(ProfileKind.allCases, id: \.self) { kind in
                        Text(scheduleTabTitle(kind, now: nowKind, previewing: model.state.preview)).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("Profile")
                .frame(maxWidth: .infinity)
                // Down onto the card's top edge; the first row makes the same room below it.
                .offset(y: Self.tabOverlap)
            }
        }
        .formStyle(.grouped)
        .onAppear { selectedTab = model.nowProfile }
        // A sticky banner that slides in from the bottom while a preview runs. As a safe-area inset
        // it takes room from the bottom of the scroll area, so it never shifts the sliders above it.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let kind = model.state.preview, let ends = model.previewEndsAt {
                PreviewBanner(model: model, kind: kind, endsAt: ends)
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 14)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.25), value: model.state.preview)
    }

    /// The selected phase's rows, as rows of the card: start, transition, the look's sliders, then
    /// "On screen now" with "Use current settings".
    @ViewBuilder
    private func profileRows(
        _ kind: ProfileKind, starts: [(kind: ProfileKind, start: Date)], now: Date
    ) -> some View {
        let settings = schedule[kind]
        let resolved = starts.first { $0.kind == kind }?.start
        Picker(
            "Starts at",
            selection: Binding(
                get: { AnchorChoice(settings.start) },
                set: { choice in
                    var new = settings
                    new.start = anchor(
                        switchingTo: choice, from: settings.start, resolvedStart: resolved, calendar: model.calendar)
                    model.send(.setProfile(kind, new))
                })
        ) {
            ForEach(AnchorChoice.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .accessibilityLabel("\(kind.title) start anchor")
        .padding(.top, Self.tabOverlap)  // room for the segmented control on the card's edge

        if let offset = settings.start.offsetMinutes {
            Stepper(
                "Offset: \(offset) min",
                value: Binding(
                    get: { min(max(offset, -180), 180) },
                    set: { v in
                        var new = settings
                        new.start = withOffset(settings.start, v)
                        model.send(.setProfile(kind, new))
                    }),
                in: -180...180, step: 5
            )
            .accessibilityLabel("\(kind.title) offset")
            .accessibilityValue(spokenMinutes(offset))
        } else if case .clock(let time) = settings.start {
            DatePicker(
                "Time",
                selection: timeBinding(
                    get: { time },
                    set: { t in
                        var new = settings
                        new.start = .clock(t)
                        model.send(.setProfile(kind, new))
                    }),
                displayedComponents: .hourAndMinute
            )
            .accessibilityLabel("\(kind.title) start time")
        }

        Text(startCaption(for: kind, starts: starts, on: now, calendar: model.calendar, locale: locale))
            .font(.caption)
            .foregroundStyle(.secondary)

        Stepper(
            "Transition: \(settings.transitionMinutes) min",
            value: Binding(
                get: { settings.transitionMinutes },
                set: { v in
                    var new = settings
                    new.transitionMinutes = v
                    model.send(.setProfile(kind, new))
                }),
            in: 0...240, step: 5
        )
        .accessibilityLabel("\(kind.title) transition")
        .accessibilityValue(spokenMinutes(settings.transitionMinutes))

        slider(
            "Temperature: \(Int(settings.adjustment.kelvin.rounded())) K", label: "\(kind.title) temperature",
            value: settings.adjustment.kelvin, range: 500...6500,
            spoken: spokenKelvin(settings.adjustment.kelvin)
        ) { v in
            var new = settings
            new.adjustment.kelvin = v
            model.send(.setProfile(kind, new))
            model.editedProfileLook(kind)
        }
        slider(
            "Brightness: \(percent(settings.adjustment.brightness))", label: "\(kind.title) brightness",
            value: settings.adjustment.brightness, range: 0...1,
            spoken: spokenPercent(settings.adjustment.brightness)
        ) { v in
            var new = settings
            new.adjustment.brightness = v
            model.send(.setProfile(kind, new))
            model.editedProfileLook(kind)
        }
        slider(
            "Deep red: \(percent(settings.adjustment.deepRed))", label: "\(kind.title) deep red",
            value: settings.adjustment.deepRed, range: 0...1,
            spoken: spokenPercent(settings.adjustment.deepRed)
        ) { v in
            var new = settings
            new.adjustment.deepRed = v
            model.send(.setProfile(kind, new))
            model.editedProfileLook(kind)
        }

        if model.magSafeLEDAvailable {
            Toggle(
                isOn: Binding(
                    get: { settings.magSafeLEDOff },
                    set: { off in
                        var new = settings
                        new.magSafeLEDOff = off
                        model.send(.setProfile(kind, new))
                    })
            ) {
                Text("Turn off MagSafe LED")
                Text("charging continues")
            }
            .toggleStyle(.switch)
            .accessibilityLabel("\(kind.title): turn off MagSafe LED, charging continues")
        }

        let keepable = model.keepableAdjustment
        let ledAvailable = model.magSafeLEDAvailable
        HStack {
            Text(onScreenNowText(model.displayedAdjustment))
                .foregroundStyle(.secondary)
            Spacer()
            Button("Use current settings") { model.send(.saveCurrentToProfile(kind)) }
                .disabled(
                    !keepableDiffers(
                        keepable: keepable, phase: settings.adjustment,
                        keepableLEDOff: ledAvailable ? model.keepableMagSafeLEDOff : nil,
                        phaseLEDOff: settings.magSafeLEDOff))
                .accessibilityHint(
                    ledAvailable
                        ? "Copies temperature, brightness, deep red and the MagSafe LED into \(kind.title)"
                        : "Copies temperature, brightness and deep red into \(kind.title)")
        }
    }

    private func slider(
        _ title: String, label: String, value: Double, range: ClosedRange<Double>, spoken: String,
        set: @escaping @MainActor (Double) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            Slider(value: Binding(get: { value }, set: set), in: range) { Text(label) }
                .labelsHidden()
                .accessibilityLabel(label)
                .accessibilityValue(spoken)
        }
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }

    private func withOffset(_ anchor: NachtlichtCore.Anchor, _ v: Int) -> NachtlichtCore.Anchor {
        switch anchor {
        case .sunrise: .sunrise(offsetMinutes: v)
        case .sunset: .sunset(offsetMinutes: v)
        case .bedtime: .bedtime(offsetMinutes: v)
        case .wake: .wake(offsetMinutes: v)
        case .clock: anchor
        }
    }

    /// A DatePicker binding for a time of day, shown on today's date in the model's calendar.
    private func timeBinding(get: @escaping () -> TimeOfDay, set: @escaping (TimeOfDay) -> Void) -> Binding<Date> {
        let calendar = model.calendar
        let day = calendar.startOfDay(for: model.clock())
        return Binding(
            get: {
                let t = get()
                return calendar.date(bySettingHour: t.hour, minute: t.minute, second: 0, of: day) ?? day
            },
            set: { date in
                let c = calendar.dateComponents([.hour, .minute], from: date)
                set(TimeOfDay(hour: c.hour ?? 0, minute: c.minute ?? 0))
            })
    }
}
