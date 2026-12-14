import SwiftUI

/// «مدوّن» for iPhone — a native shell around the live site (the new Mudawen built in Google AI Studio).
/// The site is the app: every change published on the site shows up here without a new build.
/// What the shell adds: Google sign-in that works inside the app, camera, downloads/PDF to the share
/// sheet, printing, haptics, screen kept awake while the camera is live, Arabic error screen.
@main
struct MudawenApp: App {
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

struct ShellView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> ShellController { ShellController() }
    func updateUIViewController(_ vc: ShellController, context: Context) {}
}

extension UIColor {
    static let brand = UIColor(red: 0x0F / 255, green: 0x5C / 255, blue: 0x4D / 255, alpha: 1)  // #0F5C4D
    static let paper = UIColor(red: 0xF8 / 255, green: 0xF9 / 255, blue: 0xFA / 255, alpha: 1)  // #F8F9FA
    static let mint = UIColor(red: 0xD1 / 255, green: 0xFA / 255, blue: 0xE5 / 255, alpha: 1)   // #D1FAE5
}
