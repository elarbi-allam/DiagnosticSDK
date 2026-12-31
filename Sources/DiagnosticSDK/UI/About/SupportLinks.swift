import Foundation

enum SupportLinks {
    static let websiteAddress = "diagnostic-sdk.allamelarbi.com"
    static let changelog = URL(string: "https://\(websiteAddress)/changelog")

    private static let newIssueAddress = "https://github.com/elarbi-allam/DiagnosticSDK/issues/new"

    static func bugReport(sdkVersion: String, osVersion: String, deviceName: String) -> URL? {
        var components = URLComponents(string: newIssueAddress)
        components?.queryItems = [
            URLQueryItem(name: "title", value: "[Bug] "),
            URLQueryItem(name: "labels", value: "bug"),
            URLQueryItem(name: "body", value: """
            ### What happened


            ### Steps to reproduce

            1. 

            ### What you expected


            ### Environment

            - DiagnosticSDK version: \(sdkVersion)
            - iOS version: \(osVersion)
            - Device or simulator: \(deviceName)
            """)
        ]
        return components?.url
    }
}
