import SwiftUI
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientation: UIInterfaceOrientationMask = .portrait

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        AppDelegate.orientation
    }
}

@main
struct CraveyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            // Shows the app as usual. Only when an office server is set up in Settings and that
            // server is live does this ask for a sign-in first.
            ServerGate {
                RootView()
                    .environmentObject(model)
            }
        }
    }
}
