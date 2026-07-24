import SwiftUI

@main
struct EurekaScaleLabApp: App {
    @StateObject private var controller = ScaleBluetoothController()

    var body: some Scene {
        WindowGroup {
            ContentView(controller: controller)
                .frame(minWidth: 1_040, minHeight: 720)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
