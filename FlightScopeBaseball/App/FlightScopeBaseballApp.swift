import SwiftUI

@main
struct FlightScopeBaseballApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.store)
                .environmentObject(model.profiles)
                .environmentObject(model.connection)
                .environmentObject(model.simulator)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { model.connection.appBecameActive() }
                }
        }
    }
}
