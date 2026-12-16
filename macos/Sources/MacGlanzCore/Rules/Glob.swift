// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

/// Path glob from SPEC-002 (REQ-RUL-03): `*` matches any characters except `/`,
/// `**` matches any characters including `/`, `?` matches one character except `/`,
/// and `**/` also matches zero folders. Everything else is literal, so regex
/// metacharacters in paths need no escaping.
public struct Glob: Sendable, Hashable {
    enum Token: Sendable, Hashable {
        case literal(Character)
        case anyCharacter
        case star
        case globstar
        case globstarSlash
    }

    public let pattern: String
    let tokens: [Token]

    public init(_ pattern: String) {
        self.pattern = pattern
        self.tokens = Self.tokenize(Array(pattern))
    }

    /// Dynamic programming over (token, character): linear in pattern × path length.
    public func matches(_ text: String) -> Bool {
        let chars = Array(text)
        var next = [Bool](repeating: false, count: chars.count + 1)
        next[chars.count] = true
        for token in tokens.reversed() {
            next = Self.row(for: token, chars: chars, next: next)
        }
        return next[0]
    }

    /// `row[col]` is true when this token and the ones after it match `chars[col...]`.
    private static func row(for token: Token, chars: [Character], next: [Bool]) -> [Bool] {
        var row = [Bool](repeating: false, count: chars.count + 1)
        var slashAhead = false
        for col in stride(from: chars.count, through: 0, by: -1) {
            let char: Character? = col < chars.count ? chars[col] : nil
            switch token {
            case .literal(let expected):
                row[col] = char == expected && next[col + 1]
            case .anyCharacter:
                row[col] = char != nil && char != "/" && next[col + 1]
            case .star:
                row[col] = next[col] || (char != nil && char != "/" && row[col + 1])
            case .globstar:
                row[col] = next[col] || (char != nil && row[col + 1])
            case .globstarSlash:
                if char == "/" && next[col + 1] { slashAhead = true }
                row[col] = next[col] || slashAhead
            }
        }
        return row
    }

    private static func tokenize(_ chars: [Character]) -> [Token] {
        var tokens: [Token] = []
        var index = 0
        while index < chars.count {
            let char = chars[index]
            let doubleStar = char == "*" && index + 1 < chars.count && chars[index + 1] == "*"
            if doubleStar, index + 2 < chars.count, chars[index + 2] == "/" {
                tokens.append(.globstarSlash)
                index += 3
            } else if doubleStar {
                tokens.append(.globstar)
                index += 2
            } else {
                tokens.append(char == "*" ? .star : char == "?" ? .anyCharacter : .literal(char))
                index += 1
            }
        }
        return tokens
    }
}
