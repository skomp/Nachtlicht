import NachtlichtCore
import NachtlichtPlatform
import SwiftUI

struct LocationSettingsView: View {
    let model: AppModel
    @Environment(\.locale) private var locale
    @State private var latitudeText = ""
    @State private var longitudeText = ""
    @State private var validationError: String?
    @State private var lookupError: String?
    @State private var lookingUp = false
    @State private var provider = LocationProvider()

    private var location: GeoLocation? { model.state.config.schedule.location }

    var body: some View {
        Form {
            Section {
                TextField("Latitude", text: $latitudeText)
                    .onSubmit(commit)
                    .accessibilityLabel("Latitude")
                TextField("Longitude", text: $longitudeText)
                    .onSubmit(commit)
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
                    if lookingUp { ProgressView().controlSize(.small) }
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
                        location: location, on: model.clock(), calendar: model.calendar, locale: locale)
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Sunrise and sunset today")
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: syncFields)
        .onChange(of: location) { syncFields() }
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

    private func commit() {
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
        model.send(.setLocation(GeoLocation(latitude: lat, longitude: lon)))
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
        Task { @MainActor in
            defer { lookingUp = false }
            do {
                let found = try await provider.requestOnce()
                validationError = nil
                model.send(.setLocation(found))
                syncFields()
            } catch {
                lookupError = error.localizedDescription
            }
        }
    }
}
