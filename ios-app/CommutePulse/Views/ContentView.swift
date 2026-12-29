import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            ScheduleView()
                .tabItem {
                    Label("Jadwal", systemImage: "clock.fill")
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
