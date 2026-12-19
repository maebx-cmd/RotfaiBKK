import Foundation
import MapKit

/// Schätzung für Grab Car / Grab Bike. Grab bietet keine öffentliche Preis-API –
/// Fahrzeit kommt von Apple Maps (mit Verkehr), der Preis aus den Sätzen in den Einstellungen.
struct RideEstimate: Identifiable {
    enum Kind: String { case car = "Grab Car", bike = "Grab Bike" }
    let id = UUID()
    let kind: Kind
    let minutesLow: Double
    let minutesHigh: Double
    let fareLow: Int
    let fareHigh: Int
    let km: Double
    let notes: [String]
    let fromApple: Bool
    var route: MKRoute?

    var fareMid: Int { (fareLow + fareHigh) / 2 }
}

@MainActor
enum RideEstimator {
    static func estimate(from: Place, to: Place, depart: Date, settings: AppSettings, store: NetworkStore) async -> [RideEstimate] {
        let airport = isAirport(from, store: store)
        async let carRoute = route(from: from, to: to, depart: depart, avoidHighways: false)
        async let bikeRoute = route(from: from, to: to, depart: depart, avoidHighways: true)
        let car = await carRoute
        let bike = await bikeRoute
        let straightKm = from.location.distance(from: to.location) / 1000

        // Auto
        let carKm = (car?.distance ?? straightKm * 1350) / 1000
        let carMin = (car?.expectedTravelTime ?? (carKm / 20 * 3600)) / 60
        var carNotes: [String] = []
        var extra = 0.0
        if car?.hasTolls == true {
            extra += settings.tollEstimate
            carNotes.append("inkl. ~฿\(Int(settings.tollEstimate)) Maut")
        }
        if airport {
            extra += settings.airportSurcharge
            carNotes.append("฿\(Int(settings.airportSurcharge)) Flughafenzuschlag")
        }
        if car == nil { carNotes.append("offline geschätzt") }
        let carBase = settings.carBase + settings.carPerKm * carKm
        let carEst = RideEstimate(kind: .car, minutesLow: carMin, minutesHigh: carMin * 1.3,
                                  fareLow: Int((carBase * 0.95 + extra).rounded()),
                                  fareHigh: Int((carBase * settings.surgeHigh + extra).rounded()),
                                  km: carKm, notes: carNotes, fromApple: car != nil, route: car)

        // Motorrad: keine Expressways, kommt im Stau schneller durch
        let bikeKm = (bike?.distance ?? straightKm * 1300) / 1000
        let bikeBaseMin = (bike?.expectedTravelTime ?? (bikeKm / 22 * 3600)) / 60
        var bikeNotes = ["kein Expressway"]
        if airport { bikeNotes.append("am Flughafen nur eingeschränkt") }
        if bike == nil { bikeNotes.append("offline geschätzt") }
        let bikeFare = settings.bikeBase + settings.bikePerKm * bikeKm
        let bikeEst = RideEstimate(kind: .bike, minutesLow: bikeBaseMin * 0.7, minutesHigh: bikeBaseMin * 0.95,
                                   fareLow: Int((bikeFare * 0.95).rounded()),
                                   fareHigh: Int((bikeFare * settings.surgeHigh).rounded()),
                                   km: bikeKm, notes: bikeNotes, fromApple: bike != nil, route: bike)
        return [carEst, bikeEst]
    }

    static func isAirport(_ p: Place, store: NetworkStore) -> Bool {
        let airports = ["arl:A1", "srt_dark_red:RN08"].compactMap { store.station($0) }
        return airports.contains { $0.location.distance(from: p.location) < 2500 }
    }

    static func route(from: Place, to: Place, depart: Date, avoidHighways: Bool) async -> MKRoute? {
        let req = MKDirections.Request()
        req.source = MKMapItem(placemark: MKPlacemark(coordinate: from.coordinate))
        req.destination = MKMapItem(placemark: MKPlacemark(coordinate: to.coordinate))
        req.transportType = .automobile
        req.departureDate = max(depart, Date())
        if avoidHighways {
            req.highwayPreference = .avoid
            req.tollPreference = .avoid
        }
        do {
            let res = try await MKDirections(request: req).calculate()
            return res.routes.first
        } catch {
            return nil
        }
    }

    /// Fußweg über Apple Maps (für erste/letzte Meile). nil bei Fehler/offline.
    static func walk(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) async -> MKRoute? {
        let req = MKDirections.Request()
        req.source = MKMapItem(placemark: MKPlacemark(coordinate: from))
        req.destination = MKMapItem(placemark: MKPlacemark(coordinate: to))
        req.transportType = .walking
        do {
            return try await MKDirections(request: req).calculate().routes.first
        } catch {
            return nil
        }
    }
}
