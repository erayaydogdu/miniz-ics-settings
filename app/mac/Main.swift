import SwiftUI

@main struct MiniZApp: App {
    @StateObject private var store = Store()
    var body: some Scene {
        Window("Mini-Z Settings", id: "main") { ContentView(store: store) }
    }
}
