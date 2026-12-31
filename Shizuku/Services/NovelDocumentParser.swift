import Foundation

enum NovelDocumentParser {
    static func parse(htmlData: Data) throws -> NovelDocument {
        let html = String(decoding: htmlData, as: UTF8.self)
        guard let jsonData = extractNovelJSONObject(in: html),
              let object = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let rawText = object["text"] as? String
        else {
            throw NovelReaderError.missingContent
        }

        let images = object["images"] as? [String: Any] ?? [:]
        let illusts = object["illusts"] as? [String: Any] ?? [:]
        return parse(rawText: rawText, images: images, illusts: illusts)
    }

    static func parse(
        rawText: String,
        images: [String: Any] = [:],
        illusts: [String: Any] = [:]
    ) -> NovelDocument {
        let rawPages = rawText.components(separatedBy: "[newpage]")
        let parsedPages: [[NovelDocument.Block]] = rawPages.map { pageText in
            var blocks: [NovelDocument.Block] = []
            var cursor = pageText.startIndex

            func appendText(until end: String.Index) {
                let slice = String(pageText[cursor..<end]).trimmingCharacters(in: .newlines)
                if !slice.isEmpty {
                    blocks.append(.text(parseInline(slice)))
                }
            }

            for match in pageText.matches(of: #/\[(chapter|jump|uploadedimage|pixivimage):([^\]\n]+)\]/#) {
                appendText(until: match.range.lowerBound)
                let directive = match.1
                let payload = String(match.2).trimmingCharacters(in: .whitespaces)
                switch directive {
                case "chapter":
                    if !payload.isEmpty {
                        blocks.append(.chapter(payload))
                    }
                case "jump":
                    if let targetPage = Int(payload), targetPage > 0 {
                        blocks.append(.jump(page: targetPage))
                    }
                case "uploadedimage":
                    let imageDict = images[payload] as? [String: Any]
                    let url = firstValidURL(in: imageDict?["urls"], keys: ["1200x1200", "original", "480mw"])
                    blocks.append(.image(url: url, artworkID: nil))
                default:
                    let attachment = illusts[payload] as? [String: Any]
                    let illustDict = attachment?["illust"] as? [String: Any]
                    let url = firstValidURL(in: illustDict?["images"], keys: ["medium", "original", "small"])
                    let artworkID = payload.split(separator: "-").first.flatMap { Int($0) }
                    blocks.append(.image(url: url, artworkID: artworkID))
                }
                cursor = match.range.upperBound
            }

            appendText(until: pageText.endIndex)
            return blocks
        }
        return NovelDocument(pages: parsedPages.isEmpty ? [[]] : parsedPages)
    }

    private static func firstValidURL(in candidate: Any?, keys: [String]) -> URL? {
        guard let map = candidate as? [String: Any] else { return nil }
        for key in keys {
            if let raw = map[key] as? String,
               let url = URL(string: raw),
               let scheme = url.scheme?.lowercased(),
               scheme == "https" || scheme == "http" {
                return url
            }
        }
        return nil
    }

    private static func extractNovelJSONObject(in html: String) -> Data? {
        guard let marker = html.range(
            of: #"(?<!\w)(?:"novel"|novel)\s*:\s*(?=\{)"#,
            options: .regularExpression
        ) else {
            return nil
        }

        let bytes = html[marker.upperBound...].utf8
        var depth = 0
        var inString = false
        var escaped = false

        for idx in bytes.indices {
            let byte = bytes[idx]
            if inString {
                if escaped {
                    escaped = false
                } else if byte == UInt8(ascii: "\\") {
                    escaped = true
                } else if byte == UInt8(ascii: "\"") {
                    inString = false
                }
            } else {
                switch byte {
                case UInt8(ascii: "\""):
                    inString = true
                case UInt8(ascii: "{"):
                    depth += 1
                case UInt8(ascii: "}"):
                    depth -= 1
                    if depth == 0 {
                        return Data(bytes[...idx])
                    }
                default:
                    break
                }
            }
        }
        return nil
    }

    private static func parseInline(_ text: String) -> AttributedString {
        var result = AttributedString()
        var cursor = text.startIndex

        for match in text.matches(of: #/\[\[(rb|jumpuri):([^\]\n]+?)[>＞]([^\]\n]+)\]\]/#) {
            result += AttributedString(text[cursor..<match.range.lowerBound])
            let kind = match.1
            let label = match.2.trimmingCharacters(in: .whitespaces)
            let target = match.3.trimmingCharacters(in: .whitespaces)

            var span = AttributedString(label)
            if kind == "rb" {
                span += AttributedString("（\(target)）")
            } else if let url = URL(string: target),
                      let scheme = url.scheme?.lowercased(),
                      scheme == "https" || scheme == "http" {
                span.link = url
            }
            result += span
            cursor = match.range.upperBound
        }

        result += AttributedString(text[cursor...])
        return result
    }
}
