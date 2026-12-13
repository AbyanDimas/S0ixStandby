import Foundation
import ServiceManagement
import os

private let loginLog = Logger(subsystem: "com.labrouss.S0ixStandby", category: "login")

/// Open at login (macOS 13+ SMAppService). The GPU restart watch and the
/// History record only work while the app runs, so it is turned on once, at
/// the first launch of a version that has this; after that the user's choice
/// (Setup check, or System Settings → General → Login Items) is kept.
enum LoginItem {
    private static let initializedKey = "openAtLoginInitialized"

    static var status: SMAppService.Status { SMAppService.mainApp.status }

    /// On as far as the app is concerned: registered, or waiting for the
    /// user's approval in System Settings.
    static var isOn: Bool { status == .enabled || status == .requiresApproval }

    /// Human-readable state for Setup check.
    static var statusText: String {
        switch status {
        case .enabled: return "on"
        case .requiresApproval: return "waiting for approval in System Settings → General → Login Items"
        case .notRegistered: return "off"
        case .notFound: return "not available (app not in /Applications?)"
        @unknown default: return "unknown"
        }
    }

    /// First launch only: turn it on.
    static func setDefaultOnce() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: initializedKey) else { return }
        d.set(true, forKey: initializedKey)
        if !isOn { set(true) }
    }

    @discardableResult
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginLog.info("open at login \(on ? "on" : "off", privacy: .public): \(statusText, privacy: .public)")
            return nil
        } catch {
            loginLog.error("open at login \(on ? "on" : "off", privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            return error.localizedDescription
        }
    }

    static func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}
