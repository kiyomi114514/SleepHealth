import SwiftUI
import UIKit
import Combine

@main
struct SleepHealthApp: App {
    @State private var store = SleepStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            SleepOverviewView()
                .environment(store)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .onChange(of: phase, initial: true) { _, newPhase in
                    if newPhase == .active { store.refresh() }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    store.refresh()
                }
                .onReceive(NotificationCenter.default.publisher(for: .sleepHealthDidImport)) { _ in
                    store.reloadImportedFromDisk()
                }
                .onOpenURL { url in
                    store.handleIncomingURL(url)
                }
        }
    }
}

#Preview("12 月 27 日 · 合成记录") {
    SleepOverviewView()
        .environment(SleepStore(demo: true))
        .environment(\.locale, Locale(identifier: "zh_CN"))
}
