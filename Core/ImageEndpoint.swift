import Foundation

/// Resolves references to existing, authorized contact-record images; never creates an image.
enum ImageEndpoint {
    static let defaultCalled = "https://phau.io.vn/upload/getlink.php"

    static func httpsURL(_ raw: String) -> URL? {
        guard let c = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme?.lowercased() == "https", let host = c.host, !host.isEmpty,
              c.user == nil, c.password == nil, c.fragment == nil else { return nil }
        return c.url
    }

    static func normalizedPhone(_ raw: String) -> String? {
        let phone = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet(charactersIn: "0123456789+ ()-.")
        guard phone.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        let digits = phone.filter { "0123456789".contains($0) }
        guard (7...15).contains(digits.count),
              phone.filter({ $0 == "+" }).count <= (phone.hasPrefix("+") ? 1 : 0) else { return nil }
        return phone.hasPrefix("+") ? "+" + digits : digits
    }

    struct ImageSize: Equatable {
        let width: Int
        let height: Int
    }

    static func isHTML(_ data: Data) -> Bool {
        let head = String(decoding: data.prefix(4096), as: UTF8.self).lowercased()
        return head.contains("<html") || head.contains("<!doctype") || head.contains("<svg") || head.contains("<img")
    }

    /// Returns the first inline `<svg>…</svg>` document in an HTML response.
    /// The image endpoint builds its picture in JavaScript, so this markup is
    /// the only payload the host sends.
    static func svgMarkup(from data: Data) -> String? {
        guard isHTML(data) else { return nil }
        guard let raw = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return nil }
        guard let open = raw.range(of: "<svg", options: .caseInsensitive) else { return nil }
        guard let close = raw.range(of: "</svg>", options: .caseInsensitive, range: open.lowerBound..<raw.endIndex) else { return nil }
        return String(raw[open.lowerBound..<close.upperBound])
    }

    static func svgSize(_ svg: String) -> ImageSize {
        let fallback = ImageSize(width: 1170, height: 2532)
        guard let tagEnd = svg.firstIndex(of: ">") else { return fallback }
        let tag = svg[svg.startIndex...tagEnd]
        if let w = dimension("width", in: tag), let h = dimension("height", in: tag) {
            return ImageSize(width: clamped(w, max: 4096), height: clamped(h, max: 8192))
        }
        if let box = attribute("viewBox", in: tag) {
            let parts = box.split { $0 == " " || $0 == "," || $0 == "\t" || $0 == "\n" }
            if parts.count == 4, let w = Double(parts[2]), let h = Double(parts[3]) {
                return ImageSize(width: clamped(w, max: 4096), height: clamped(h, max: 8192))
            }
        }
        return fallback
    }

    /// Finds an `<img src>` in an HTML response and resolves it to an HTTPS URL.
    static func htmlImageLink(from data: Data, relativeTo base: URL?) -> URL? {
        guard isHTML(data) else { return nil }
        guard let raw = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return nil }
        var searchStart = raw.startIndex
        while searchStart < raw.endIndex,
              let tagStart = raw.range(of: "<img", options: .caseInsensitive, range: searchStart..<raw.endIndex) {
            let afterName = raw.index(tagStart.lowerBound, offsetBy: 4)
            let tagEnd = raw.range(of: ">", range: afterName..<raw.endIndex)?.upperBound ?? raw.endIndex
            let tag = raw[tagStart.lowerBound..<tagEnd]
            if let src = attribute("src", in: tag), !src.isEmpty {
                if let url = httpsURL(src) { return url }
                if let base = base, let url = URL(string: src, relativeTo: base),
                   httpsURL(url.absoluteString) != nil { return url }
            }
            searchStart = tagEnd
        }
        return nil
    }

    private static func dimension(_ name: String, in tag: Substring) -> Double? {
        guard var value = attribute(name, in: tag)?.lowercased() else { return nil }
        if value.hasSuffix("px") { value.removeLast(2) }
        return Double(value.trimmingCharacters(in: .whitespaces))
    }

    private static func clamped(_ value: Double, max limit: Double) -> Int {
        Int(max(1, min(value.rounded(), limit)))
    }

    private static func attribute(_ name: String, in tag: Substring) -> String? {
        var searchStart = tag.startIndex
        while searchStart < tag.endIndex,
              let range = tag.range(of: name, options: .caseInsensitive, range: searchStart..<tag.endIndex) {
            let before = range.lowerBound == tag.startIndex ? nil : tag[tag.index(before: range.lowerBound)]
            let isBoundary = before == nil || before == "<" || before == " " ||
                             before == "\t" || before == "\n" || before == "\r"
            if isBoundary, range.upperBound < tag.endIndex, tag[range.upperBound] == "=" {
                var value = tag[tag.index(after: range.upperBound)...]
                while let first = value.first, first == " " || first == "\t" || first == "\n" || first == "\r" {
                    value = value.dropFirst()
                }
                guard let quote = value.first else { return nil }
                if quote == "\"" || quote == "'" {
                    let rest = value.dropFirst()
                    guard let end = rest.firstIndex(of: quote) else { return nil }
                    return String(rest[..<end])
                }
                let end = value.firstIndex { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" || $0 == "/" || $0 == ">" } ?? value.endIndex
                let text = String(value[..<end])
                return text.isEmpty ? nil : text
            }
            searchStart = range.upperBound
        }
        return nil
    }

    static func requestURL(endpoint: String, phone: String) -> URL? {
        guard let number = normalizedPhone(phone), let base = httpsURL(endpoint),
              var c = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
        var items = (c.queryItems ?? []).filter { $0.name != "phone" }
        items.append(URLQueryItem(name: "phone", value: number))
        c.queryItems = items
        // PHP treats a literal plus in query values as a space.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url
    }

    static func imageURL(from data: Data) -> URL? {
        guard let raw = String(data: data, encoding: .utf8) else { return nil }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = httpsURL(cleaned) { return url }
        guard let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        if let link = value as? String { return httpsURL(link) }
        if let object = value as? [String: Any] {
            for key in ["url", "link", "image_url", "download_url"] {
                if let link = object[key] as? String, let url = httpsURL(link) { return url }
            }
        }
        return nil
    }

    /// Extracts the exact PNG stream if a PHP response includes a BOM or stray
    /// bytes before/after the file. It does not render, edit or re-encode pixels.
    /// ImageIO still validates the returned stream before it is displayed.
    static func pngPayload(from data: Data) -> Data? {
        let signature = Data([137, 80, 78, 71, 13, 10, 26, 10])
        guard data.count >= 20 else { return nil }
        let headEnd = data.index(data.startIndex, offsetBy: min(data.count, 4096))
        guard let sig = data.range(of: signature, in: data.startIndex..<headEnd) else { return nil }
        var cursor = sig.upperBound
        var first = true
        while data.endIndex - cursor >= 12 {
            let n = (Int(data[cursor]) << 24) | (Int(data[cursor + 1]) << 16) |
                    (Int(data[cursor + 2]) << 8) | Int(data[cursor + 3])
            guard n <= data.endIndex - cursor - 12 else { return nil }
            let kind = data[(cursor + 4)..<(cursor + 8)]
            if first {
                guard n == 13, kind.elementsEqual([73, 72, 68, 82]) else { return nil }
                first = false
            }
            cursor += n + 12
            if kind.elementsEqual([73, 69, 78, 68]) {
                guard n == 0 else { return nil }
                return Data(data[sig.lowerBound..<cursor])
            }
        }
        return nil
    }

}
