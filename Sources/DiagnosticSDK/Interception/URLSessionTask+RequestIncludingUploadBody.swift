import Foundation

#if canImport(DiagnosticSDKObjC)
import DiagnosticSDKObjC
#endif

extension URLSessionTask {

    var requestIncludingUploadBody: URLRequest? {
        guard var request = originalRequest ?? currentRequest else { return nil }

        if request.httpBody == nil, let uploadBody = DiagnosticSDKNetworkHooks.uploadBody(for: self) {
            request.httpBody = uploadBody
        }
        return request
    }
}
