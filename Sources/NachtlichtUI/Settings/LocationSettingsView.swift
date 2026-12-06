import NachtlichtCore
import NachtlichtPlatform
import SwiftUI

/// Rounds a coordinate to 2 decimals (about 1 km), as `LocationProvider` does.
func roundedCoordinate(_ v: Double) -> Double { (v * 100).rounded() / 100 }

func roundedLocation(latitude: Double, longitude: Double) -> GeoLocation {
    GeoLocation(latitude: roundedCoordinate(latitude), longitude: roundedCoordinate(longitude))
}

struct LocationSettingsView: View {
    let model: AppModel
    @Environment(\.locale) private var locale
    @State private var latitudeText = ""
    @State private var longitudeText = ""
    @State private var validationError: String?
    @State private var lookupError: String?
    @State private var lookingUp = false
    @State private var provider = LocationProvider()
    @State private var lookupTask: Task<Void, Never>?
    /// Identifies the current lookup; a finished older lookup leaves the state alone.
    @State private var lookupID: UUID?
    @FocusState private var focused: Field?

    private enum Field { case latitude, longitude }

    private var location: GeoLocation? { model.state.config.schedule.location }

    var body: some View {
        let now = model.lastEvaluated  // read so "today" refreshes after midnight
        return Form {
            Section {
                TextField("Latitude", text: $latitudeText)
                    .focused($focused, equals: .latitude)
                    .onSubmit { commit(force: true) }
                    .accessibilityLabel("Latitude")
                TextField("Longitude", text: $longitudeText)
                    .focused($focused, equals: .longitude)
                    .onSubmit { commit(force: true) }
                    .accessibilityLabel("Longitude")
                if let validationError {
                    Text(validationError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Text("Press Return to apply typed coordinates.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Button("Use current location") { useCurrentLocation() }
                        .disabled(lookingUp)
                        .accessibilityLabel("Use current location")
                    Button("Clear") { clear() }
                        .disabled(location == nil && latitudeText.isEmpty && longitudeText.isEmpty)
                        .accessibilityLabel("Clear location")
                    if lookingUp {
                        ProgressView().controlSize(.small).accessibilityLabel("Looking up location")
                    }
                }
                if let lookupError {
                    Text(lookupError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section {
                Text(
                    locationCaption(
                        location: location, on: max(now, model.clock()), calendar: model.calendar, locale: locale)
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: syncFields)
        .onChange(of: location) { syncFields() }
        .onChange(of: focused) { old, new in
            if old != nil, old != new { commit(force: false) }
        }
        .onDisappear {
            lookupTask?.cancel()
            lookupTask = nil
            lookupID = nil
            lookingUp = false
        }
    }

    private static let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(2))

    private func syncFields() {
        guard let location else {
            latitudeText = ""
            longitudeText = ""
            return
        }
        latitudeText = location.latitude.formatted(Self.style.locale(locale))
        longitudeText = location.longitude.formatted(Self.style.locale(locale))
        validationError = nil
    }

    private func parse(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let v = try? Double(trimmed, format: FloatingPointFormatStyle<Double>.number.locale(locale), lenient: false),
            v.isFinite
        else { return nil }
        return v
    }

    /// Text the fields show for the stored location (empty without one).
    private var displayedTexts: (String, String) {
        guard let location else { return ("", "") }
        return (
            location.latitude.formatted(Self.style.locale(locale)),
            location.longitude.formatted(Self.style.locale(locale)))
    }

    /// `force` is true for Return, which always validates. Focus loss only commits edited, complete input.
    private func commit(force: Bool) {
        if !force {
            guard (latitudeText, longitudeText) != displayedTexts else { return }
            guard !latitudeText.isEmpty, !longitudeText.isEmpty else { return }
        }
        guard let lat = parse(latitudeText) else {
            validationError = "Latitude must be a number between −90 and 90"
            return
        }
        guard (-90...90).contains(lat) else {
            validationError = "Latitude must be between −90 and 90"
            return
        }
        guard let lon = parse(longitudeText) else {
            validationError = "Longitude must be a number between −180 and 180"
            return
        }
        guard (-180...180).contains(lon) else {
            validationError = "Longitude must be between −180 and 180"
            return
        }
        validationError = nil
        model.send(.setLocation(roundedLocation(latitude: lat, longitude: lon)))
        syncFields()
    }

    private func clear() {
        validationError = nil
        lookupError = nil
        latitudeText = ""
        longitudeText = ""
        model.send(.setLocation(nil))
    }

    private func useCurrentLocation() {
        guard !lookingUp else { return }
        lookingUp = true
        lookupError = nil
        // A cancelled lookup may finish after a newer one started; the token keeps it from touching
        // the newer lookup's state.
        let id = UUID()
        lookupID = id
        lookupTask = Task { @MainActor in
            defer {
                if lookupID == id {
                    lookingUp = false
                    lookupTask = nil
                    lookupID = nil
                }
            }
            do {
                let found = try await provider.requestOnce()
                guard !Task.isCancelled, lookupID == id else { return }
                validationError = nil
                model.send(.setLocation(found))
                syncFields()
            } catch is CancellationError {
                return
            } catch {
                if lookupID == id { lookupError = error.localizedDescription }
            }
        }
    }
}
