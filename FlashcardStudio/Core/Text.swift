import Foundation

// Text rules that match the plugin's: white space, exact (not look-alike) comparison and line handling.

private let blanks: Set<UInt32> = Set([32, 160, 5760, 8232, 8233, 8239, 8287, 12288, 65279] + Array(9...13) + Array(8192...8202))

extension String {
    var trimmedStart: String { String(String.UnicodeScalarView(unicodeScalars.drop { blanks.contains($0.value) })) }
    var trimmedEnd: String {
        var view = unicodeScalars[...]
        while let last = view.last, blanks.contains(last.value) { view = view.dropLast() }
        return String(String.UnicodeScalarView(view))
    }
    var trimmed: String { trimmedStart.trimmedEnd }

    var lines: [String] { split(on: "\n") }

    func split(on mark: Unicode.Scalar) -> [String] {
        unicodeScalars.split(separator: mark, omittingEmptySubsequences: false).map { String(String.UnicodeScalarView($0)) }
    }

    /// Every line ending as a line feed.
    var plainLineEnds: String {
        guard utf8.contains(13) else { return self }
        return (replacingOccurrences(of: "\r\n", with: "\n", options: .literal) as String)
            .replacingOccurrences(of: "\r", with: "\n", options: .literal)
    }

    func same(as other: String) -> Bool { utf8.elementsEqual(other.utf8) }

    /// The text before and after the first place the mark is found.
    func cut(at mark: String) -> (before: String, after: String)? {
        guard !mark.isEmpty, let found = range(of: mark, options: .literal) else { return nil }
        return (String(self[..<found.lowerBound]), String(self[found.upperBound...]))
    }

    func has(_ mark: String) -> Bool { range(of: mark, options: .literal) != nil }

    func replacingFirst(_ text: String, with new: String) -> String {
        guard let (before, after) = cut(at: text) else { return self }
        return before + new + after
    }
}

/// A regular expression. Use \z for the end of the text.
struct Pattern {
    private let regex: NSRegularExpression

    init(_ pattern: String, ignoringCase: Bool = false) {
        regex = try! NSRegularExpression(pattern: pattern, options: ignoringCase ? .caseInsensitive : [])
    }

    func matches(_ text: String) -> Bool { regex.firstMatch(in: text, range: NSRange(location: 0, length: text.utf16.count)) != nil }

    /// The whole match and its groups.
    func first(_ text: String) -> [String?]? { regex.firstMatch(in: text, range: NSRange(location: 0, length: text.utf16.count)).map { groups($0, text) } }

    func all(_ text: String) -> [[String?]] { regex.matches(in: text, range: NSRange(location: 0, length: text.utf16.count)).map { groups($0, text) } }

    func removing(from text: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: text.utf16.count), withTemplate: "")
    }

    private func groups(_ match: NSTextCheckingResult, _ text: String) -> [String?] {
        (0..<match.numberOfRanges).map { match.range(at: $0).location == NSNotFound ? nil : (text as NSString).substring(with: match.range(at: $0)) }
    }
}

/// The cyrb53 hash by bryc (public domain), as the plugin uses it for question texts.
func cyrb53(_ text: String) -> String {
    var a: UInt32 = 0xdeadbeef, b: UInt32 = 0x41c6ce57
    for unit in text.utf16 {
        a = (a ^ UInt32(unit)) &* 2_654_435_761
        b = (b ^ UInt32(unit)) &* 1_597_334_677
    }
    a = ((a ^ (a >> 16)) &* 2_246_822_507) ^ ((b ^ (b >> 13)) &* 3_266_489_909)
    b = ((b ^ (b >> 16)) &* 2_246_822_507) ^ ((a ^ (a >> 13)) &* 3_266_489_909)
    return String(UInt64(b & 2_097_151) << 32 | UInt64(a), radix: 16)
}

/// A note's text with its frontmatter as blank lines, so line numbers stay right.
func withoutFrontmatter(_ note: String) -> String {
    let text = note.plainLineEnds
    var lines = text.lines
    guard lines.count > 1, lines[0].same(as: "---"), let end = lines.dropFirst().firstIndex(where: { $0.same(as: "---") }) else { return text }
    for i in 0...end { lines[i] = "" }
    return lines.joined(separator: "\n")
}
