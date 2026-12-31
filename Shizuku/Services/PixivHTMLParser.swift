import Foundation

enum PixivHTMLParser {
    static func attributedCaption(from html: String) -> AttributedString? {
        let trimmed = html.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var result = AttributedString()
        var currentIndex = trimmed.startIndex
        var activeLink: URL?
        var isBold = false

        func appendPlain(_ raw: Substring) {
            let decoded = decodeEntities(String(raw))
            guard !decoded.isEmpty else { return }
            var piece = AttributedString(decoded)
            if let activeLink {
                piece.link = activeLink
            }
            if isBold {
                piece.inlinePresentationIntent = .stronglyEmphasized
            }
            result.append(piece)
        }

        while currentIndex < trimmed.endIndex {
            guard let tagStart = trimmed[currentIndex...].firstIndex(of: "<") else {
                appendPlain(trimmed[currentIndex...])
                break
            }
            if tagStart > currentIndex {
                appendPlain(trimmed[currentIndex..<tagStart])
            }
            guard let tagEnd = trimmed[tagStart...].firstIndex(of: ">") else {
                appendPlain(trimmed[tagStart...])
                break
            }

            let rawTag = trimmed[trimmed.index(after: tagStart)..<tagEnd]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let lowered = rawTag.lowercased()

            if lowered.hasPrefix("br") {
                result.append(AttributedString("\n"))
            } else if lowered == "/p" || lowered == "/div" {
                if !result.characters.isEmpty && result.characters.last != "\n" {
                    result.append(AttributedString("\n"))
                }
            } else if lowered.hasPrefix("a ") || lowered == "a" {
                activeLink = extractHref(from: rawTag)
            } else if lowered == "/a" {
                activeLink = nil
            } else if lowered == "strong" || lowered == "b" {
                isBold = true
            } else if lowered == "/strong" || lowered == "/b" {
                isBold = false
            }

            currentIndex = trimmed.index(after: tagEnd)
        }

        // Trim leading/trailing whitespace and stray trailing newlines from block tags
        // while preserving all inline link and emphasis attributes.
        while let first = result.characters.first, first.isWhitespace || first.isNewline {
            let next = result.characters.index(after: result.startIndex)
            result.removeSubrange(result.startIndex..<next)
        }
        while let last = result.characters.last, last.isWhitespace || last.isNewline {
            let prev = result.characters.index(before: result.endIndex)
            result.removeSubrange(prev..<result.endIndex)
        }

        return result.characters.isEmpty ? nil : result
    }

    static func plainText(from html: String) -> String {
        guard let attributed = attributedCaption(from: html) else { return "" }
        return String(attributed.characters).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractHref(from tagContent: String) -> URL? {
        let pattern = #"href\s*=\s*["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(
                  in: tagContent,
                  range: NSRange(tagContent.startIndex..., in: tagContent)
              ),
              let range = Range(match.range(at: 1), in: tagContent)
        else {
            return nil
        }
        let href = decodeEntities(String(tagContent[range]))
        if href.hasPrefix("pixiv://") {
            return nil
        }
        return URL(string: href)
    }

    private static func decodeEntities(_ text: String) -> String {
        var output = text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")

        guard let regex = try? NSRegularExpression(pattern: #"&#(x?[0-9A-Fa-f]+);"#) else {
            return output
        }
        let matches = regex.matches(in: output, range: NSRange(output.startIndex..., in: output))
        for match in matches.reversed() {
            guard let fullRange = Range(match.range(at: 0), in: output),
                  let codeRange = Range(match.range(at: 1), in: output)
            else { continue }
            let token = output[codeRange]
            let scalarValue: UInt32?
            if token.hasPrefix("x") || token.hasPrefix("X") {
                scalarValue = UInt32(token.dropFirst(), radix: 16)
            } else {
                scalarValue = UInt32(token, radix: 10)
            }
            if let scalarValue, let scalar = UnicodeScalar(scalarValue) {
                output.replaceSubrange(fullRange, with: String(Character(scalar)))
            }
        }
        return output
    }
}
