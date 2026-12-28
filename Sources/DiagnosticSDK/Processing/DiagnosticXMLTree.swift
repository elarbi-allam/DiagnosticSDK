import Foundation

enum DiagnosticXMLTree {
    static let attributeKeyPrefix = "@"
    static let textKey = "#text"

    static func value(parsing data: Data) -> DiagnosticJSONValue? {
        let parser = XMLParser(data: data)
        let treeBuilder = DiagnosticXMLTreeBuilder()
        parser.delegate = treeBuilder
        guard parser.parse(), let rootElement = treeBuilder.rootElement else { return nil }
        return .object([DiagnosticJSONMember(key: rootElement.name, value: rootElement.treeValue)])
    }

    static func declaration(in text: String) -> String? {
        let trimmedText = text.drop { $0.isWhitespace }
        guard trimmedText.hasPrefix("<?xml"), let declarationEnd = trimmedText.range(of: "?>") else { return nil }
        return String(trimmedText[..<declarationEnd.upperBound])
    }

    static func text(of value: DiagnosticJSONValue, declaration: String?) -> String {
        guard case .object(let members) = value else { return "" }
        let elementsText = members.map { elementText(named: $0.key, value: $0.value) }.joined()
        return (declaration ?? "") + elementsText
    }

    private static func elementText(named name: String, value: DiagnosticJSONValue) -> String {
        switch value {
        case .array(let elements):
            return elements.map { elementText(named: name, value: $0) }.joined()
        case .object(let members):
            let attributes = members
                .filter { $0.key.hasPrefix(attributeKeyPrefix) }
                .map { " \($0.key.dropFirst(attributeKeyPrefix.count))=\"\(escaped(scalarText(of: $0.value)))\"" }
                .joined()
            let content = members
                .filter { !$0.key.hasPrefix(attributeKeyPrefix) }
                .map { $0.key == textKey ? escaped(scalarText(of: $0.value)) : elementText(named: $0.key, value: $0.value) }
                .joined()
            return content.isEmpty ? "<\(name)\(attributes)/>" : "<\(name)\(attributes)>\(content)</\(name)>"
        case .string, .number, .bool, .null:
            return "<\(name)>\(escaped(scalarText(of: value)))</\(name)>"
        }
    }

    private static func scalarText(of value: DiagnosticJSONValue) -> String {
        value.editableText ?? DiagnosticJSONPrinter.compactText(of: value)
    }

    private static func escaped(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

private final class DiagnosticXMLElement {
    let name: String
    let attributes: [(name: String, value: String)]
    var children: [DiagnosticXMLElement] = []
    var text = ""

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
            .sorted { $0.key < $1.key }
            .map { (name: $0.key, value: $0.value) }
    }

    var treeValue: DiagnosticJSONValue {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !attributes.isEmpty || !children.isEmpty else { return .string(trimmedText) }
        let attributeMembers = attributes.map {
            DiagnosticJSONMember(key: DiagnosticXMLTree.attributeKeyPrefix + $0.name, value: .string($0.value))
        }
        let textMembers = trimmedText.isEmpty ? [] : [DiagnosticJSONMember(key: DiagnosticXMLTree.textKey, value: .string(trimmedText))]
        return .object(attributeMembers + childMembers + textMembers)
    }

    private var childMembers: [DiagnosticJSONMember] {
        var orderedNames: [String] = []
        var childrenByName: [String: [DiagnosticXMLElement]] = [:]
        for child in children {
            if childrenByName[child.name] == nil {
                orderedNames.append(child.name)
            }
            childrenByName[child.name, default: []].append(child)
        }
        return orderedNames.map { name in
            let namedChildren = childrenByName[name] ?? []
            let value: DiagnosticJSONValue = namedChildren.count == 1
                ? namedChildren[0].treeValue
                : .array(namedChildren.map(\.treeValue))
            return DiagnosticJSONMember(key: name, value: value)
        }
    }
}

private final class DiagnosticXMLTreeBuilder: NSObject, XMLParserDelegate {
    private(set) var rootElement: DiagnosticXMLElement?
    private var openElements: [DiagnosticXMLElement] = []

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName: String?,
        attributes attributeDict: [String: String]
    ) {
        guard openElements.count < DiagnosticJSONParser.maximumNestingDepth else {
            parser.abortParsing()
            return
        }
        let element = DiagnosticXMLElement(name: qualifiedName ?? elementName, attributes: attributeDict)
        if let parentElement = openElements.last {
            parentElement.children.append(element)
        } else {
            rootElement = element
        }
        openElements.append(element)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        openElements.last?.text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        openElements.last?.text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        openElements.removeLast()
    }
}
