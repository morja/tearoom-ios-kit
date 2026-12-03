import SwiftUI

/// An empty app around the StoreKit flow tests: StoreKitTest needs an app process with a bundle ID (ADR-0004).
@main
struct TestHostApp: App {
    var body: some Scene {
        WindowGroup {
            Text("tearoom-ios-kit test host")
        }
    }
}
