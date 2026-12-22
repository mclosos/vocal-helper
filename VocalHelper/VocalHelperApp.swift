import SwiftUI

@main
struct VocalHelperApp: App {
    var body: some Scene {
        // A single window: a second model would overwrite the saved sequences and scales with its own copy.
        Window("Vocal Helper", id: "main") {
            ContentView()
        }
    }
}
