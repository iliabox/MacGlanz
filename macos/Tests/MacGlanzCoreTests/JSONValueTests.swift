// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// The typed JSON value: literals, typed accessors, subscripts and Codable round-trips.
/// Decoding tries Bool before Int64 because JSON `true` bridges to a number.
final class JSONValueTests: XCTestCase {
    func testLiteralsBuildTheMatchingCase() {
        let value: JSONValue = ["nil": nil, "bool": true, "int": 42, "double": 2.5, "string": "x", "array": [1, "a"]]

        XCTAssertEqual(value["nil"], .null)
        XCTAssertEqual(value["bool"], .bool(true))
        XCTAssertEqual(value["int"], .int(42))
        XCTAssertEqual(value["double"], .double(2.5))
        XCTAssertEqual(value["string"], .string("x"))
        XCTAssertEqual(value["array"], .array([.int(1), .string("a")]))
    }

    func testTypedAccessorsReturnTheValueOrNilForOtherTypes() {
        XCTAssertTrue(JSONValue.null.isNull)
        XCTAssertFalse(JSONValue.int(1).isNull)
        XCTAssertEqual(JSONValue.bool(true).boolValue, true)
        XCTAssertNil(JSONValue.int(1).boolValue)
        XCTAssertEqual(JSONValue.int(42).intValue, 42)
        XCTAssertEqual(JSONValue.double(2.9).intValue, 2, "a double accessor truncates")
        for huge in [1e30, -1e30, .infinity, .nan] {
            XCTAssertNil(JSONValue.double(huge).intValue, "\(huge) does not fit: nil, not a crash")
        }
        XCTAssertNil(JSONValue.string("42").intValue)
        XCTAssertEqual(JSONValue.int(2).doubleValue, 2.0)
        XCTAssertEqual(JSONValue.double(2.5).doubleValue, 2.5)
        XCTAssertNil(JSONValue.bool(true).doubleValue)
        XCTAssertEqual(JSONValue.string("x").stringValue, "x")
        XCTAssertEqual(JSONValue.array([.int(1)]).arrayValue, [.int(1)])
        XCTAssertEqual(JSONValue.object(["k": .int(1)]).objectValue, ["k": .int(1)])
    }

    func testSubscriptsWorkOnObjectsAndArraysOnly() {
        let object: JSONValue = ["k": .string("v")]
        let array: JSONValue = [.int(1), .int(2)]

        XCTAssertEqual(object["k"], .string("v"))
        XCTAssertNil(object["missing"])
        XCTAssertNil(object[0])
        XCTAssertEqual(array[1], .int(2))
        XCTAssertNil(array["k"])
        XCTAssertNil(JSONValue.null["k"])
    }

    func testDecodingPicksTheMostSpecificCase() throws {
        func decode(_ json: String) throws -> JSONValue {
            try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
        }

        XCTAssertEqual(try decode("null"), .null)
        XCTAssertEqual(try decode("true"), .bool(true), "a JSON bool is not decoded as a number")
        XCTAssertEqual(try decode("42"), .int(42))
        XCTAssertEqual(try decode("2.5"), .double(2.5))
        XCTAssertEqual(try decode("\"x\""), .string("x"))
        XCTAssertEqual(try decode("[1, \"a\"]"), .array([.int(1), .string("a")]))
        XCTAssertEqual(try decode("{\"k\": 1}"), .object(["k": .int(1)]))
    }

    func testCodableRoundTripKeepsEveryCase() throws {
        let values: [JSONValue] = [.null, .bool(false), .int(-7), .double(0.5), .string("s"),
                                   .array([.null, .int(1)]), .object(["k": .bool(true)])]

        for value in values {
            let data = try JSONEncoder().encode(value)
            let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
            XCTAssertEqual(decoded, value)
        }
    }

    func testADecoderThatFailsEveryDecodeThrows() {
        XCTAssertThrowsError(try JSONValue(from: FailingDecoder())) { error in
            XCTAssertTrue(error is DecodingError, "expected DecodingError, got \(error)")
        }
    }
}

/// A decoder whose single-value container rejects every type, so no case matches.
private struct FailingDecoder: Decoder {
    var codingPath: [any CodingKey] { [] }
    var userInfo: [CodingUserInfoKey: Any] { [:] }

    func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        throw DecodingError.typeMismatch(Key.self, DecodingError.Context(codingPath: [], debugDescription: "unsupported"))
    }

    func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
        throw DecodingError.typeMismatch(Any.self, DecodingError.Context(codingPath: [], debugDescription: "unsupported"))
    }

    func singleValueContainer() throws -> any SingleValueDecodingContainer { FailingContainer() }
}

private struct FailingContainer: SingleValueDecodingContainer {
    var codingPath: [any CodingKey] { [] }

    private static var failure: DecodingError {
        DecodingError.typeMismatch(Any.self, DecodingError.Context(codingPath: [], debugDescription: "unsupported"))
    }

    func decodeNil() -> Bool { false }
    func decode(_ type: Bool.Type) throws -> Bool { throw Self.failure }
    func decode(_ type: String.Type) throws -> String { throw Self.failure }
    func decode(_ type: Double.Type) throws -> Double { throw Self.failure }
    func decode(_ type: Float.Type) throws -> Float { throw Self.failure }
    func decode(_ type: Int.Type) throws -> Int { throw Self.failure }
    func decode(_ type: Int8.Type) throws -> Int8 { throw Self.failure }
    func decode(_ type: Int16.Type) throws -> Int16 { throw Self.failure }
    func decode(_ type: Int32.Type) throws -> Int32 { throw Self.failure }
    func decode(_ type: Int64.Type) throws -> Int64 { throw Self.failure }
    func decode(_ type: UInt.Type) throws -> UInt { throw Self.failure }
    func decode(_ type: UInt8.Type) throws -> UInt8 { throw Self.failure }
    func decode(_ type: UInt16.Type) throws -> UInt16 { throw Self.failure }
    func decode(_ type: UInt32.Type) throws -> UInt32 { throw Self.failure }
    func decode(_ type: UInt64.Type) throws -> UInt64 { throw Self.failure }
    func decode<T: Decodable>(_ type: T.Type) throws -> T { throw Self.failure }
}
