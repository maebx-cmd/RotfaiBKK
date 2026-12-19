import SwiftUI

@main
struct RotfaiApp: App {
    @StateObject private var store = NetworkStore.shared
    @StateObject private var settings = AppSettings.shared
    @StateObject private var location = LocationService.shared
    @StateObject private var saved = SavedStore.shared
    @StateObject private var trips = TripStore.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(settings)
                .environmentObject(location)
                .environmentObject(saved)
                .environmentObject(trips)
                .tint(Theme.accentDark)
                .preferredColorScheme(.light)
        }
    }
}

struct RootView: View {
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            TripsHomeView()
                .tabItem { Label("Reisen", systemImage: "suitcase") }
                .tag(0)
            HomeView()
                .tabItem { Label("Route", systemImage: "mappin.and.ellipse") }
                .tag(1)
            LinesView()
                .tabItem { Label("Linien", systemImage: "tram.fill") }
                .tag(2)
            SavedView()
                .tabItem { Label("Gemerkt", systemImage: "star") }
                .tag(3)
        }
    }
}
