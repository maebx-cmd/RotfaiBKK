import Foundation
import CoreLocation
import MapKit

@MainActor
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationService()

    @Published var location: CLLocation?
    @Published var status: CLAuthorizationStatus
    private let manager = CLLocationManager()

    private override init() {
        status = .notDetermined
        super.init()
        status = manager.authorizationStatus
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 25
    }

    var isDenied: Bool { status == .denied || status == .restricted }

    func start() {
        if status == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        Task { @MainActor in
            self.status = s
            if s == .authorizedWhenInUse || s == .authorizedAlways { self.manager.startUpdatingLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last else { return }
        Task { @MainActor in self.location = l }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

/// Ortssuche über Apple Maps (MKLocalSearchCompleter), auf die Region Bangkok begrenzt.
@MainActor
final class PlaceSearch: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var results: [MKLocalSearchCompletion] = []
    @Published var query = "" { didSet { completer.queryFragment = query } }
    private let completer = MKLocalSearchCompleter()

    static let region = MKCoordinateRegion(center: .init(latitude: 13.76, longitude: 100.56),
                                           latitudinalMeters: 70_000, longitudinalMeters: 70_000)

    override init() {
        super.init()
        completer.delegate = self
        completer.region = PlaceSearch.region
        completer.resultTypes = [.pointOfInterest, .address]
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let r = completer.results
        Task { @MainActor in self.results = Array(r.prefix(15)) }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in self.results = [] }
    }

    func resolve(_ c: MKLocalSearchCompletion) async -> Place? {
        let req = MKLocalSearch.Request(completion: c)
        req.region = PlaceSearch.region
        guard let item = try? await MKLocalSearch(request: req).start().mapItems.first else { return nil }
        let coord = item.placemark.coordinate
        return Place(id: "poi:\(c.title)|\(c.subtitle)", name: item.name ?? c.title, subtitle: c.subtitle,
                     lat: coord.latitude, lon: coord.longitude)
    }

    /// Direktsuche (Enter-Taste) ohne Vorschlag.
    func searchDirect(_ text: String) async -> [Place] {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = text
        req.region = PlaceSearch.region
        guard let items = try? await MKLocalSearch(request: req).start().mapItems else { return [] }
        return items.prefix(10).map { item in
            let c = item.placemark.coordinate
            return Place(id: "poi:\(item.name ?? text)|\(c.latitude)", name: item.name ?? text,
                         subtitle: item.placemark.title ?? "", lat: c.latitude, lon: c.longitude)
        }
    }
}
