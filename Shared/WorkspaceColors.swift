import SwiftUI
import UIKit
extension Workspace {
    var color: Color { self == .home ? Color(red: 77/255, green: 127/255, blue: 224/255) : Color(red: 49/255, green: 149/255, blue: 107/255) }
    var readableAccent: Color {
        let home = self == .home
        return Color(UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return home ? UIColor(red: 77/255, green: 127/255, blue: 224/255, alpha: 1) : UIColor(red: 49/255, green: 149/255, blue: 107/255, alpha: 1)
            }
            return home ? UIColor(red: 0.19, green: 0.37, blue: 0.71, alpha: 1) : UIColor(red: 0.14, green: 0.44, blue: 0.31, alpha: 1)
        })
    }
}
