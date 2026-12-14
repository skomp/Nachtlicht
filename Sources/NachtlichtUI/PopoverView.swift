import AppKit
import NachtlichtCore
import SwiftUI

struct PopoverView: View {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings
    @Environment(\.locale) private var locale

    /// What the sliders show: the effective adjustment (the interpolated schedule value while automatic).
    private var manual: DisplayAdjustment { model.displayedAdjustment }

    /// Brightness actually shown on screen, relative to the same colour at full brightness.
    private var effectiveBrightness: Double {
        let floor = model.state.config.safetyFloor
        let full = DisplayAdjustment(kelvin: manual.kelvin, deepRed: manual.deepRed, brightness: 1)
        let reference = luminance(gains(for: full, floor: floor))
        return reference > 0 ? luminance(gains(for: manual, floor: floor)) / reference : manual.brightness
    }

    var body: some View {
        let disabled = model.isDisabledNow
        let status = model.status
        let config = model.state.config
        let target = Schedule.target(at: model.clock(), schedule: config.schedule, calendar: model.calendar)

        VStack(alignment: .leading, spacing: 0) {
            header(disabled: disabled, status: status, target: target)

            if model.configRecovered {
                recoveryNotice
            }

            Divider().padding(.horizontal, popoverInset).padding(.vertical, 6)

            followScheduleCard(status: status, target: target)

            screenSection(disabled: disabled, status: status)

            otherLightsSection(disabled: disabled)

            Divider().padding(.horizontal, popoverInset).padding(.vertical, 6)

            MenuRowMenu(title: "Turn off for", accessibilityLabel: "Turn off Nachtlicht for") {
                Button("15 minutes") { model.send(.disable(.minutes(15))) }
                Button("1 hour") { model.send(.disable(.minutes(60))) }
                Button("Until tomorrow") { model.send(.disable(.untilTomorrow)) }
            }
            MenuRow(title: "Settings…", shortcut: ",", accessibilityLabel: "Open settings") {
                openSettings()
                NSApp.activate()
            }

            Divider().padding(.horizontal, popoverInset).padding(.vertical, 6)

            MenuRow(title: "Quit Nachtlicht", shortcut: "q") { NSApplication.shared.terminate(nil) }

            if model.hotKeyAttempted && !model.hotKeyRegistered {
                Text("⚠︎ Emergency shortcut unavailable")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, popoverInset)
                    .padding(.top, 6)
                    .accessibilityLabel("Emergency shortcut unavailable")
            }
        }
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(width: 300)
        .onAppear { model.refreshMagSafeLEDAvailability() }
    }

    /// "Nachtlicht" with the on/off switch, and the phase (or "Off until …") under it.
    private func header(disabled: Bool, status: AppStatus, target: ScheduleTarget) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            SwitchRow(
                title: "Nachtlicht", bold: true,
                isOn: Binding(get: { !disabled }, set: { model.send($0 ? .enable : .disable(.indefinitely)) }))
            Text(popoverHeaderLine(for: status, target: target, calendar: model.calendar, locale: locale))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, popoverInset)
    }

    private var recoveryNotice: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(recoveryNoticeText(backupWritten: model.configBackupWritten))
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            PillButton(title: "Dismiss", accessibilityLabel: "Dismiss settings notice") {
                model.dismissRecoveryNotice()
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.yellow.opacity(0.18)))
        .padding(.horizontal, 10)
        .padding(.top, 8)
    }

    /// The Follow schedule switch with a second line of fixed height: during an override "Paused until …"
    /// and Resume, otherwise the next profile. The fixed height keeps the sliders below from moving when an
    /// override starts in the middle of a drag.
    private func followScheduleCard(status: AppStatus, target: ScheduleTarget) -> some View {
        SwitchRow(
            title: "Follow schedule",
            isOn: Binding(get: { model.state.config.automatic }, set: { model.send(.setAutomatic($0)) })
        ) {
            HStack(alignment: .center, spacing: 8) {
                if let paused = pausedCardLine(status, calendar: model.calendar, locale: locale) {
                    Text(paused)
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                    PillButton(title: "Resume", accessibilityLabel: "Resume schedule") {
                        model.send(.resumeSchedule)
                    }
                } else {
                    Text(scheduleCardLine(
                        automatic: model.state.config.automatic, target: target,
                        calendar: model.calendar, locale: locale))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if case .automatic(let scheduled) = status {
                        PillButton(title: "Start now", accessibilityLabel: "Start \(scheduled.nextProfile.title) now") {
                            model.send(.startNextPhase)
                        }
                    }
                }
            }
            .frame(height: 22)
        }
        .padding(.horizontal, popoverInset)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.07)))
        .padding(.horizontal, 10)
    }

    /// "Screen": the display row (sync off, several displays), the three sliders and "Save to <phase>".
    @ViewBuilder
    private func screenSection(disabled: Bool, status: AppStatus) -> some View {
        SectionHeading(text: disabled ? "Screen · changes apply when on" : "Screen")
            .padding(.bottom, 4)

        let online = model.onlineDisplays
        if online.count > 1 && !model.state.config.syncDisplays {
            let names = pickerNames(online)
            let selected = model.state.selectedDisplay ?? online[0].key
            MenuRowMenu(
                title: "Display", value: names[selected] ?? online.first { $0.key == selected }?.name,
                accessibilityLabel: "Display to adjust"
            ) {
                Picker(
                    "Display",
                    selection: Binding(get: { selected }, set: { model.send(.selectDisplay($0)) })
                ) {
                    ForEach(online, id: \.key) { d in
                        Text(names[d.key] ?? d.name).tag(d.key)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        }

        VStack(spacing: 8) {
            ControlSlider(
                value: Binding(get: { manual.kelvin }, set: { model.send(.setKelvin($0)) }), in: 500...6500,
                systemImage: "thermometer.sun", valueText: kelvinValueText(manual.kelvin, locale: locale),
                accessibilityLabel: "Color temperature",
                accessibilityValue: "\(spokenKelvin(manual.kelvin)), nominal")
            ControlSlider(
                value: Binding(get: { manual.brightness }, set: { model.send(.setBrightness($0)) }), in: 0...1,
                systemImage: "sun.min",
                valueText: sliderValueText(brightness: manual.brightness, effective: effectiveBrightness),
                accessibilityLabel: "Brightness",
                accessibilityValue: spokenBrightness(manual.brightness, effective: effectiveBrightness))
            ControlSlider(
                value: Binding(get: { manual.deepRed }, set: { model.send(.setDeepRed($0)) }), in: 0...1,
                systemImage: "circle.fill", imageTint: .red, valueText: deepRedValueText(manual.deepRed),
                accessibilityLabel: "Deep red", accessibilityValue: spokenPercent(manual.deepRed))
        }
        .opacity(disabled ? 0.5 : 1)
        .padding(.horizontal, popoverInset)
        .padding(.vertical, 4)

        let phase = model.nowProfile
        if offersSaveToPhase(
            status: status, keepable: model.keepableAdjustment,
            phase: model.state.config.schedule[phase].adjustment,
            keepableLEDOff: model.magSafeLEDAvailable ? model.keepableMagSafeLEDOff : nil,
            phaseLEDOff: model.state.config.schedule[phase].magSafeLEDOff)
        {
            HStack {
                Text("Keep these values?")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                PillButton(title: "Save to \(phase.title)") { model.send(.saveCurrentToProfile(phase)) }
                    .accessibilityHint(
                        model.magSafeLEDAvailable
                            ? "Copies temperature, brightness, deep red and the MagSafe LED into \(phase.title)"
                            : "Copies temperature, brightness and deep red into \(phase.title)")
            }
            .padding(.horizontal, popoverInset)
            .padding(.vertical, 4)
        }
    }

    /// "Other lights": the MagSafe LED switch (only while the helper answers) and the row that opens
    /// System Settings › Keyboard (both builds). Below the sliders, so nothing above them moves.
    @ViewBuilder
    private func otherLightsSection(disabled: Bool) -> some View {
        SectionHeading(text: "Other lights")
            .padding(.top, 4)
            .padding(.bottom, 2)

        if model.magSafeLEDAvailable {
            SwitchRow(
                title: "MagSafe LED",
                isOn: Binding(
                    get: { !model.displayedMagSafeLEDOff },
                    set: { model.send(.setMagSafeLEDOff(!$0)) }))
                .opacity(disabled ? 0.5 : 1)
                .padding(.horizontal, popoverInset)
                .padding(.vertical, 4)
        }
        MenuRow(
            title: "Keyboard Light Settings…", trailing: "↗",
            accessibilityLabel: "Keyboard light settings, opens System Settings"
        ) {
            NSWorkspace.shared.open(keyboardSettingsURL)
        }
    }
}

/// The text of the settings-recovery notice; it promises a backup only when one was written.
func recoveryNoticeText(backupWritten: Bool) -> String {
    let base = "Your settings could not be read, so Nachtlicht started with defaults."
    return backupWritten
        ? base + " The old file was kept as config.json.corrupt."
        : base + " The old file could not be kept."
}
