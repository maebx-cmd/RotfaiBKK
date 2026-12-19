import SwiftUI

@main
struct RotfaiApp: App {
    @StateObject private var store = NetworkStore.shared
    @StateObject private var settings = AppSettings.shared
    @StateObject private var location = LocationService.shared
    @StateObject private var saved = SavedStore.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(settings)
                .environmentObject(location)
                .environmentObject(saved)
                .tint(Theme.accentDark)
                .preferredColorScheme(.light)
        }
    }
}

struct RootView: View {
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            HomeView()
                .tabItem { Label("Route", systemImage: "mappin.and.ellipse") }
                .tag(0)
            LinesView()
                .tabItem { Label("Linien", systemImage: "tram.fill") }
                .tag(1)
            SavedView()
                .tabItem { Label("Gemerkt", systemImage: "star") }
                .tag(2)
        }
    }
}
