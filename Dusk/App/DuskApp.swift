import SwiftData
import SwiftUI

@main
struct DuskApp: App {
    init() {
        Appearance.configure()
        #if DEBUG
        SampleData.seedIfRequested()
        #endif
    }

    var body: some Scene {
        WindowGroup { RootView() }
            .modelContainer(Store.shared)
    }
}
