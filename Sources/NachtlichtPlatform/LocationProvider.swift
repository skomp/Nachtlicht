import CoreLocation
import Foundation
import NachtlichtCore

public enum LocationError: Error, Sendable {
    case denied, timedOut, failed
}

/// One-shot approximate location lookup. Throws on denial, failure or a 30 s timeout.
/// Coordinates are rounded to 2 decimals for privacy.
@MainActor
public final class LocationProvider {
    private var lookup: Lookup?

    public init() {}

    public func requestOnce() async throws -> GeoLocation {
        // A second request while one is running cancels the first with `failed`.
        lookup?.finish(.failure(LocationError.failed))
        let lookup = Lookup()
        self.lookup = lookup
        defer { if self.lookup === lookup { self.lookup = nil } }
        return try await withTaskCancellationHandler {
            try await lookup.run()
        } onCancel: {
            Task { @MainActor in lookup.finish(.failure(CancellationError())) }
        }
    }
}

/// Owns the manager and the continuation; `finish` resumes the continuation exactly once.
@MainActor
private final class Lookup: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<GeoLocation, any Error>?
    private var timeout: Task<Void, Never>?
    private var finished = false
    private var early: Result<GeoLocation, any Error>?

    func run() async throws -> GeoLocation {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<GeoLocation, any Error>) in
            continuation = c
            if let early { c.resume(with: early); continuation = nil; return }
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyReduced
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
                self?.finish(.failure(LocationError.timedOut))
            }
            handle(manager.authorizationStatus)
        }
    }

    func finish(_ result: Result<GeoLocation, any Error>) {
        guard !finished else { return }
        finished = true
        timeout?.cancel()
        manager.stopUpdatingLocation()
        manager.delegate = nil
        if let c = continuation {
            continuation = nil
            c.resume(with: result)
        } else {
            early = result  // finished before `run` installed the continuation; `run` resumes with it
        }
    }

    private func handle(_ status: CLAuthorizationStatus) {
        switch status {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .restricted, .denied:
            finish(.failure(LocationError.denied))
        default:
            manager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard !finished else { return }
        handle(manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last else { return }
        let round = { (v: Double) in (v * 100).rounded() / 100 }
        finish(.success(GeoLocation(
            latitude: round(l.coordinate.latitude), longitude: round(l.coordinate.longitude))))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        finish(.failure(error))
    }
}

extension LocationError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .denied: "Location access is denied. Allow it in System Settings → Privacy & Security → Location Services."
        case .timedOut: "The location lookup timed out."
        case .failed: "The location could not be determined."
        }
    }
}
