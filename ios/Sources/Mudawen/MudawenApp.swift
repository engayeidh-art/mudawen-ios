import SwiftUI

/// «مدوّن» for iPhone. Native: the camera, photos kept as files, uploads that go on with the phone locked,
/// sign-in, downloads to the share sheet, printing, haptics. The other screens come from the site, so a
/// change published there shows up here without a new build.
@main
struct MudawenApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ShellView()
                .ignoresSafeArea()
                .environment(\.layoutDirection, .rightToLeft)
        }
        .onChange(of: phase) { p in   // iOS 16-compatible form
            if p == .background { Bridge.setKeepAwake(false) }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ app: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        _ = MediaStore.shared     // picks up uploads iOS continued while the app was closed
        return true
    }

    func application(_ app: UIApplication, handleEventsForBackgroundURLSession id: String, completionHandler: @escaping () -> Void) {
        guard id == MediaStore.sessionID else { completionHandler(); return }
        MediaStore.shared.backgroundDone = completionHandler
    }
}

struct ShellView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> ShellController { ShellController() }
    func updateUIViewController(_ vc: ShellController, context: Context) {}
}

extension UIColor {
    static let brand = UIColor(red: 0x0F / 255, green: 0x5C / 255, blue: 0x4D / 255, alpha: 1)  // #0F5C4D
    static let paper = UIColor(red: 0xF8 / 255, green: 0xF9 / 255, blue: 0xFA / 255, alpha: 1)  // #F8F9FA
    static let mint = UIColor(red: 0xD1 / 255, green: 0xFA / 255, blue: 0xE5 / 255, alpha: 1)   // #D1FAE5
}
