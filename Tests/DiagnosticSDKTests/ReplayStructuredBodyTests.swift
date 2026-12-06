import XCTest
@testable import DiagnosticSDK

final class ReplayStructuredBodyTests: XCTestCase {

    func testFormBodyIsEditedAsFields() {
        let body = ReplayEditableBody(storedValue: "user=jane+doe&city=Paris%2FNord", encoding: .text, contentType: "application/x-www-form-urlencoded")

        XCTAssertEqual(body, .structured(.formURLEncoded, .object([
            DiagnosticJSONMember(key: "user", value: .string("jane doe")),
            DiagnosticJSONMember(key: "city", value: .string("Paris/Nord"))
        ])))
    }

    func testEditedFormBodyIsEncodedBack() {
        let value: DiagnosticJSONValue = .object([
            DiagnosticJSONMember(key: "user", value: .string("jane doe")),
            DiagnosticJSONMember(key: "note", value: .string("a&b=c"))
        ])

        XCTAssertEqual(ReplayStructuredBodyFormat.formURLEncoded.storedText(of: value), "user=jane%20doe&note=a%26b%3Dc")
    }

    func testXMLBodyKeepsAttributesRepeatedElementsAndText() {
        let xml = "<?xml version=\"1.0\"?><order id=\"7\"><item>Tea</item><item>Milk</item><note lang=\"fr\">Vite</note></order>"

        let body = ReplayEditableBody(storedValue: xml, encoding: .text, contentType: "application/xml")

        XCTAssertEqual(body, .structured(.xml(declaration: "<?xml version=\"1.0\"?>"), .object([
            DiagnosticJSONMember(key: "order", value: .object([
                DiagnosticJSONMember(key: "@id", value: .string("7")),
                DiagnosticJSONMember(key: "item", value: .array([.string("Tea"), .string("Milk")])),
                DiagnosticJSONMember(key: "note", value: .object([
                    DiagnosticJSONMember(key: "@lang", value: .string("fr")),
                    DiagnosticJSONMember(key: "#text", value: .string("Vite"))
                ]))
            ]))
        ])))
    }

    func testEditedXMLBodyIsWrittenBackAndParsesToTheSameTree() throws {
        let xml = "<?xml version=\"1.0\"?><order id=\"7\"><item>Tea</item><item>Milk</item><empty/></order>"
        guard case .structured(let format, let value) = ReplayEditableBody(storedValue: xml, encoding: .text, contentType: "text/xml") else {
            return XCTFail("The XML body should be editable")
        }
        let itemPath = DiagnosticJSONPath.root.appending(.key("order")).appending(.key("item")).appending(.index(0))
        let editedValue = value.replacingValue(at: itemPath, with: .string("Tea & Lemon"))

        let storedText = format.storedText(of: editedValue)

        XCTAssertEqual(storedText, "<?xml version=\"1.0\"?><order id=\"7\"><item>Tea &amp; Lemon</item><item>Milk</item><empty></empty></order>")
        XCTAssertEqual(ReplayEditableBody(storedValue: storedText, encoding: .text, contentType: "text/xml"), .structured(format, editedValue))
    }

    func testPlainTextBodyStaysReadOnlyText() {
        let body = ReplayEditableBody(storedValue: "Hello", encoding: .text, contentType: "text/plain")

        XCTAssertEqual(body, .text("Hello"))
    }

    func testEditableTreeMarksOnlyTheChangedLineAndItsParents() throws {
        var tree = ReplayEditableTree(
            value: .object([DiagnosticJSONMember(key: "name", value: .string("Jane")), DiagnosticJSONMember(key: "age", value: .number("30"))]),
            originalValue: .object([DiagnosticJSONMember(key: "name", value: .string("Jane")), DiagnosticJSONMember(key: "age", value: .number("30"))]),
            allowsTypeChanges: true
        )
        let agePath = DiagnosticJSONPath.root.appending(.key("age"))

        tree.beginEditingValue(at: agePath)
        tree.commitEditedValueText("31", at: agePath)

        XCTAssertNil(tree.editingTarget)
        XCTAssertEqual(tree.rows.filter(tree.isModified).map(\.path), [.root, agePath])
    }

    func testCancelledEditLeavesTheValueUnchanged() {
        var tree = ReplayEditableTree(value: .object([DiagnosticJSONMember(key: "name", value: .string("Jane"))]), originalValue: nil, allowsTypeChanges: false)
        let namePath = DiagnosticJSONPath.root.appending(.key("name"))

        tree.beginEditingValue(at: namePath)
        tree.endEditing()

        XCTAssertNil(tree.editingTarget)
        XCTAssertEqual(tree.value.value(at: namePath), .string("Jane"))
    }
}
