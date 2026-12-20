import SwiftData
import SwiftUI

@main
struct OvertApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                Text("Study").tabItem { Label("Study", systemImage: "book") }
                Text("History").tabItem { Label("History", systemImage: "film.stack") }
                Text("Stats").tabItem { Label("Stats", systemImage: "chart.bar") }
            }
        }
        .modelContainer(for: Session.self)
    }
}
