import Foundation

enum AppRelease {
    static let sourceVersion = "3.3.0"
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? sourceVersion }
    static var name: String { "EV app iOS " + version }
    static let uiTestSessionID = UUID(uuidString: ProcessInfo.processInfo.environment["EV_UI_TEST_ID"] ?? "") ?? UUID()
    static let preferences: UserDefaults = {
        guard isUITesting else { return .standard }
        return UserDefaults(suiteName: "pl.elektrovolt.serwis.uitests." + uiTestSessionID.uuidString)!
    }()
    static var isUITesting: Bool {
        #if DEBUG && targetEnvironment(simulator)
        return ProcessInfo.processInfo.arguments.contains("--ev-ui-test")
        #else
        return false
        #endif
    }
}
