import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            WidgetHubView()
                .tabItem {
                    Label("Widget Saya", systemImage: "square.grid.2x2.fill")
                }

            RoutePlannerView()
                .tabItem {
                    Label("Rute & Peta", systemImage: "map.fill")
                }

            CostTrackerView()
                .tabItem {
                    Label("Biaya", systemImage: "creditcard.fill")
                }
        }
        .tint(Theme.sky)
    }
}
