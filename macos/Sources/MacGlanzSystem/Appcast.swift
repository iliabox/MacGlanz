// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// One release in a Sparkle appcast.
struct AppcastItem: Equatable {
    var build: String?
    var version: String?
    var channel: String?
    var minimumSystemVersion: String?
}

/// Reads the releases of a Sparkle appcast (RSS with the `sparkle:` namespace). Read only.
enum Appcast {
    struct Unreadable: Error {}

    static func items(in data: Data) throws -> [AppcastItem] {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else { throw Unreadable() }
        return reader.items
    }

    private final class Reader: NSObject, XMLParserDelegate {
        private(set) var items: [AppcastItem] = []
        private var current: AppcastItem?
        private var text = ""

        func parser(
            _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
            qualifiedName qName: String?, attributes: [String: String] = [:]
        ) {
            text = ""
            if elementName == "item" {
                current = AppcastItem()
            } else if elementName == "enclosure", var item = current {
                item.build = item.build ?? attributes["sparkle:version"]
                item.version = item.version ?? attributes["sparkle:shortVersionString"]
                current = item
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch elementName {
            case "item":
                if let current { items.append(current) }
                current = nil
            case "sparkle:version": current?.build = value
            case "sparkle:shortVersionString": current?.version = value
            case "sparkle:channel": current?.channel = value
            case "sparkle:minimumSystemVersion": current?.minimumSystemVersion = value
            default: break
            }
        }
    }
}
