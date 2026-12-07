import XCTest
@testable import DiagnosticSDK

final class CapturedBodyTests: XCTestCase {

    func testDeclaredContentTypesAreClassified() {
        XCTAssertEqual(NetworkContentType.kind(ofDeclaredContentType: "application/json; charset=utf-8"), .json)
        XCTAssertEqual(NetworkContentType.kind(ofDeclaredContentType: "application/problem+json"), .json)
        XCTAssertEqual(NetworkContentType.kind(ofDeclaredContentType: "application/x-ndjson"), .jsonLines)
        XCTAssertEqual(NetworkContentType.kind(ofDeclaredContentType: "application/x-www-form-urlencoded"), .formURLEncoded)
        XCTAssertEqual(NetworkContentType.kind(ofDeclaredContentType: "application/soap+xml"), .xml)
        XCTAssertEqual(NetworkContentType.kind(ofDeclaredContentType: "text/html; charset=ISO-8859-1"), .html)
        XCTAssertEqual(NetworkContentType.kind(ofDeclaredContentType: "text/csv"), .plainText)
        XCTAssertEqual(NetworkContentType.kind(ofDeclaredContentType: "application/graphql"), .plainText)
        XCTAssertEqual(NetworkContentType.kind(ofDeclaredContentType: "multipart/form-data; boundary=abc"), .multipart)
        XCTAssertEqual(NetworkContentType.kind(ofDeclaredContentType: "image/png"), .image)
        XCTAssertEqual(NetworkContentType.kind(ofDeclaredContentType: "application/pdf"), .binary)
        XCTAssertNil(NetworkContentType.kind(ofDeclaredContentType: nil))
    }

    func testUndeclaredContentTypeIsSniffed() {
        XCTAssertEqual(NetworkContentType.kind(ofContentType: nil, sniffing: Data(#" {"a":1}"#.utf8)), .json)
        XCTAssertEqual(NetworkContentType.kind(ofContentType: nil, sniffing: Data("<root/>".utf8)), .xml)
        XCTAssertEqual(NetworkContentType.kind(ofContentType: nil, sniffing: Data("plain".utf8)), .plainText)
        XCTAssertEqual(NetworkContentType.kind(ofContentType: nil, sniffing: Data([0x89, 0x50, 0x4E, 0x47, 0x00])), .binary)
    }

    func testSniffingReadsOnlyTheStartAndToleratesACutCharacter() {
        var data = Data(repeating: UInt8(ascii: "a"), count: 511)
        data.append(contentsOf: Array("é".utf8))
        data.append(0)

        XCTAssertEqual(NetworkContentType.kind(ofContentType: nil, sniffing: data), .plainText)
    }

    func testTextualBodyIsStoredAsText() {
        let body = CapturedBody(data: Data("a=1&b=two".utf8), contentType: "application/x-www-form-urlencoded")

        XCTAssertEqual(body.storedValue, "a=1&b=two")
        XCTAssertEqual(body.encoding, .text)
        XCTAssertEqual(body.sizeBytes, 9)
        XCTAssertNil(body.captureLimitBytes)
        XCTAssertNil(body.omission)
    }

    func testTextThatLooksLikeBase64RoundTripsUnchanged() {
        let body = CapturedBody(data: Data("true".utf8), contentType: "text/plain")

        let restoredData = CapturedBody.data(fromStoredValue: body.storedValue, encoding: body.encoding, contentType: "text/plain")

        XCTAssertEqual(restoredData, Data("true".utf8))
    }

    func testDeclaredCharsetRoundTrips() {
        let contentType = "text/html; charset=ISO-8859-1"
        let originalData = "café".data(using: .isoLatin1)!

        let body = CapturedBody(data: originalData, contentType: contentType)
        let restoredData = CapturedBody.data(fromStoredValue: body.storedValue, encoding: body.encoding, contentType: contentType)

        XCTAssertEqual(body.storedValue, "café")
        XCTAssertEqual(restoredData, originalData)
    }

    func testMultipartKeepsTextPartsAndDescribesBinaryParts() {
        var multipartData = Data("--abc\r\nContent-Disposition: form-data; name=\"title\"\r\n\r\nHoliday\r\n".utf8)
        multipartData.append(Data("--abc\r\nContent-Disposition: form-data; name=\"photo\"\r\nContent-Type: image/jpeg\r\n\r\n".utf8))
        multipartData.append(Data(repeating: 0xFF, count: 4_096))
        multipartData.append(Data("\r\n--abc--".utf8))

        let body = CapturedBody(data: multipartData, contentType: "multipart/form-data; boundary=abc")

        XCTAssertEqual(body.encoding, .text)
        XCTAssertEqual(body.sizeBytes, multipartData.count)
        XCTAssertTrue(body.storedValue?.contains("Holiday") == true)
        XCTAssertTrue(body.storedValue?.contains("[Binary content not stored · 4.0 KB · SHA-256 ") == true)
        XCTAssertLessThan(body.storedValue?.utf8.count ?? .max, 600)
    }

    func testBinaryBodyIsOmittedButKeepsItsSize() {
        let body = CapturedBody(data: Data(repeating: 0xFF, count: 512), contentType: "application/pdf")

        XCTAssertNil(body.storedValue)
        XCTAssertEqual(body.omission, .binaryContent)
        XCTAssertEqual(body.sizeBytes, 512)
    }

    func testBodyOverTheLimitIsNotStoredButKeepsItsSizeAndTheLimit() {
        let oversizedData = Data(repeating: UInt8(ascii: "a"), count: 1_024 + 10)

        let body = CapturedBody(data: oversizedData, contentType: "text/plain", maximumStoredByteCount: 1_024)

        XCTAssertNil(body.storedValue)
        XCTAssertEqual(body.omission, .sizeLimitExceeded)
        XCTAssertEqual(body.sizeBytes, oversizedData.count)
        XCTAssertEqual(body.captureLimitBytes, 1_024)
    }

    func testBodyAtTheLimitIsStoredWhole() {
        let data = Data(repeating: UInt8(ascii: "a"), count: 1_024)

        let body = CapturedBody(data: data, contentType: "text/plain", maximumStoredByteCount: 1_024)

        XCTAssertEqual(body.storedValue?.utf8.count, 1_024)
        XCTAssertNil(body.omission)
    }

    func testRejectedBodySaysItsSizeAndTheLimit() {
        let formattedBody = CapturedBodyPresentation.formattedBody(
            data: nil,
            contentType: "application/json",
            omission: .sizeLimitExceeded,
            sizeBytes: 5_557_452,
            captureLimitBytes: 2_097_152
        )

        guard case .notCaptured(let message) = formattedBody else { return XCTFail("The body should be reported as not captured") }
        XCTAssertEqual(message, "Body of 5.3 MB is over the 2.0 MB capture limit, so it was not stored.")
    }

    func testUnobservedTextualBodyKeepsItsSizeAndReason() {
        let body = CapturedBody(data: nil, receivedByteCount: 2048, contentType: "application/json")

        XCTAssertNil(body.storedValue)
        XCTAssertEqual(body.sizeBytes, 2048)
        XCTAssertEqual(body.omission, .notObservableForTaskType)
    }

    func testUnobservedBinaryBodyIsReportedAsBinary() {
        let body = CapturedBody(data: nil, receivedByteCount: 2048, contentType: "application/octet-stream")

        XCTAssertEqual(body.omission, .binaryContent)
        XCTAssertEqual(body.sizeBytes, 2048)
    }

    func testEmptyBodyStoresNothing() {
        let body = CapturedBody(data: nil, contentType: "application/json")

        XCTAssertNil(body.storedValue)
        XCTAssertNil(body.omission)
        XCTAssertEqual(body.sizeBytes, 0)
    }

    func testLegacyRequestBodyIsReadAsText() {
        let request = RequestDetails(url: "https://example.com", method: "POST", headers: nil, bodyBase64: "abcd", bodySizeBytes: 4)

        XCTAssertEqual(request.bodyData, Data("abcd".utf8))
    }
}
