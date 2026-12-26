import SwiftUI

@main struct MiniZApp: App {
    @StateObject private var store = Store()
    @AppStorage("acceptedRisk") private var accepted = false
    var body: some Scene {
        Window("Mini-Z Settings", id: "main") {
            ContentView(store: store)
                .background { Color.clear.sheet(isPresented: Binding(get: { !accepted }, set: { _ in })) { RiskNotice { accepted = true }.interactiveDismissDisabled() } }
        }.commands {
            CommandGroup(replacing: .help) { HelpButton(title: "Mini-Z Settings Help").keyboardShortcut("?") }
            CommandGroup(replacing: .importExport) {
                Button("Open Setup File…") { store.openPanel() }.keyboardShortcut("o").disabled(store.busy)
                Button("Export Setup…") { store.exportPanel() }.keyboardShortcut("e").disabled(store.backup == nil || store.busy)
            }
        }
        Window("Mini-Z Settings Help", id: "help") { GuideView() }.defaultSize(width: 680, height: 780)
    }
}
