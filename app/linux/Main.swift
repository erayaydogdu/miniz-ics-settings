import CGtk
import Foundation

nonisolated(unsafe) private var window: MainWindow?

@main struct MiniZ {
    @MainActor static func main() {
        let app = ui_app("io.github.erayaydogdu.miniz-settings")!
        on(app, "activate") {
            if let window { ui_window_present(window.win); return }     // already open: bring it to the front
            connectMainQueue()
            let w = MainWindow(store: Store(), app: app); window = w
            ui_window_present(w.win)
            if !UserDefaults.standard.bool(forKey: "acceptedRisk") { w.askRisk { UserDefaults.standard.set(true, forKey: "acceptedRisk"); UserDefaults.standard.synchronize() } }
        }
        exit(ui_app_run(app))
    }
}
