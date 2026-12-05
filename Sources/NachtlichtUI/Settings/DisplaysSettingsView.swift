import NachtlichtCore
import NachtlichtPlatform
import SwiftUI

/// One row of the Displays tab.
struct DisplayRow: Equatable, Identifiable {
    var key: DisplayKey
    /// The live name for an online display, else the remembered one.
    var name: String
    var online: Bool
    /// The remembered settings, or defaults for an online display not remembered yet.
    var settings: DisplaySettings
    /// The renderer in use; nil for an offline display.
    var route: Route?

    var id: DisplayKey { key }
}

/// Every known or online display: online ones first, then offline ones. Each group is sorted by name
/// (`localizedStandardCompare`), ties by key.
func displayRows(known: [DisplayKey: DisplaySettings], online: [DisplayInfo]) -> [DisplayRow] {
    var rows: [DisplayRow] = []
    var seen = Set<DisplayKey>()
    for d in online where seen.insert(d.key).inserted {
        let settings = known[d.key] ?? DisplaySettings(name: d.name)
        rows.append(
            DisplayRow(
                key: d.key, name: d.name, online: true, settings: settings,
                route: route(for: d, choice: settings.renderer)))
    }
    for (key, settings) in known where !seen.contains(key) {
        rows.append(DisplayRow(key: key, name: settings.name, online: false, settings: settings, route: nil))
    }
    return rows.sorted { a, b in
        if a.online != b.online { return a.online }
        switch a.name.localizedStandardCompare(b.name) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return a.key < b.key
        }
    }
}

/// Names for the popover's display picker. Displays that share a name are numbered by key: the first
/// keeps the name, the next get " (2)", " (3)" and so on.
func pickerNames(_ displays: [DisplayInfo]) -> [DisplayKey: String] {
    var result: [DisplayKey: String] = [:]
    for group in Dictionary(grouping: displays, by: \.name).values {
        for (i, d) in group.sorted(by: { $0.key < $1.key }).enumerated() {
            result[d.key] = i == 0 ? d.name : "\(d.name) (\(i + 1))"
        }
    }
    return result
}

extension Route {
    var title: String {
        switch self {
        case .gamma: "Gamma"
        case .overlay: "Overlay"
        }
    }
}

extension RendererChoice {
    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .gamma: "Gamma table"
        case .overlay: "Overlay"
        }
    }

    static let pickerOrder: [RendererChoice] = [.automatic, .gamma, .overlay]
}

struct DisplaysSettingsView: View {
    let model: AppModel

    var body: some View {
        let rows = displayRows(known: model.state.config.displays, online: model.onlineDisplays)
        Form {
            Section {
                Toggle(
                    "Sync displays",
                    isOn: Binding(
                        get: { model.state.config.syncDisplays }, set: { model.send(.setSyncDisplays($0)) })
                )
                .accessibilityLabel("Sync displays")
            }

            ForEach(rows) { row in
                section(for: row)
            }

            Section {
                Text("Overlay only dims and tints; use it for displays that ignore colour tables.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func section(for row: DisplayRow) -> some View {
        let title = row.online ? row.name : "\(row.name) (not connected)"
        Section {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                if let route = row.route {
                    Text(route.title)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(row.route.map { "\(row.name), uses \($0.title)" } ?? title)

            Picker(
                "Renderer",
                selection: Binding(
                    get: { row.settings.renderer },
                    set: { model.send(.setDisplayRenderer(row.key, $0)) })
            ) {
                ForEach(RendererChoice.pickerOrder, id: \.self) { Text($0.title).tag($0) }
            }
            .accessibilityLabel("\(row.name) renderer")

            Toggle(
                "Exclude from adjustments",
                isOn: Binding(
                    get: { row.settings.excluded },
                    set: { model.send(.setDisplayExcluded(row.key, $0)) })
            )
            .accessibilityLabel("Exclude \(row.name) from adjustments")

            if !row.online {
                Button("Forget", role: .destructive) { model.send(.forgetDisplay(row.key)) }
                    .accessibilityLabel("Forget \(row.name)")
            }
        }
        .foregroundStyle(row.online ? .primary : .secondary)
    }
}
