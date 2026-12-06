import Foundation

extension Data {
    init?(base64URLEncoded value: String) {
        var base64Value = value
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64Value.count % 4
        if remainder > 0 {
            base64Value += String(repeating: "=", count: 4 - remainder)
        }
        self.init(base64Encoded: base64Value)
    }
}
