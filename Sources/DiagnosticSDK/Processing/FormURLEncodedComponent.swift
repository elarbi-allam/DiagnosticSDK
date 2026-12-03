import Foundation

enum FormURLEncodedComponent {
    static func decoded(_ component: Substring) -> String {
        let componentWithSpaces = component.replacingOccurrences(of: "+", with: " ")
        return componentWithSpaces.removingPercentEncoding ?? componentWithSpaces
    }
}
