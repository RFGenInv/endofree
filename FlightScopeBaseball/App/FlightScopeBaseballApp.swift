import SwiftUI

@main
struct FlightScopeBaseballApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.store)
                .environmentObject(model.profiles)
                .environmentObject(model.connection)
                .environmentObject(model.simulator)
        }
    }
}
