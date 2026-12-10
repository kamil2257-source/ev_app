import Foundation

// A signer may rename the App Group without rewriting Info.plist. The own
// provisioning profile supplies lookup hints only; iOS still enforces access
// through containerURL, so this never grants an unavailable entitlement.
enum WidgetGroupResolver {
    static let baseID = "group.pl.elektrovolt.serwis.kamil"
    static func identifiers(configured: String?, profile: Data?) -> [String] {
        var values: [String] = []
        if let configured, configured.hasPrefix("group."), !configured.contains("$(") { values.append(configured) }
        if let profile,
           let begin = profile.range(of: Data("<?xml".utf8)),
           let end = profile.range(of: Data("</plist>".utf8), in: begin.lowerBound..<profile.endIndex),
           let object = try? PropertyListSerialization.propertyList(from: profile.subdata(in: begin.lowerBound..<end.upperBound), format: nil),
           let dictionary = object as? [String: Any],
           let entitlements = dictionary["Entitlements"] as? [String: Any],
           let groups = entitlements["com.apple.security.application-groups"] as? [String] {
            for group in groups.sorted() where group.hasPrefix("group.") && (group == baseID || group.hasPrefix(baseID + ".") || group.hasSuffix("." + baseID)) {
                values.append(group)
            }
        }
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}
