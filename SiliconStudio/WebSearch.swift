import Foundation

/// Web search for silli — DuckDuckGo Lite HTML scrape, no API key needed.
enum WebSearch {

    struct Result {
        let title: String
        let url: String
        let snippet: String
    }

    /// Returns up to `limit` organic results for `query`.
    static func search(_ query: String, limit: Int = 5) async -> [Result] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty,
              let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://lite.duckduckgo.com/lite/?q=\(q)") else { return [] }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36",
                     forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let html = String(data: data, encoding: .utf8) else { return [] }
        return parse(html).prefix(limit).map { $0 }
    }

    // MARK: - Parsing

    private static func parse(_ html: String) -> [Result] {
        var results: [Result] = []
        // Result links: <a rel="nofollow" href="//duckduckgo.com/l/?uddg=ENCODED&...">Title</a>
        let linkRE = try? NSRegularExpression(
            pattern: #"<a[^>]+rel="nofollow"[^>]+href="([^"]+)"[^>]*>(.*?)</a>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators])
        // Snippets: <td class='result-snippet'>...</td>
        let snipRE = try? NSRegularExpression(
            pattern: #"class=['"]result-snippet['"][^>]*>(.*?)</td>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators])
        guard let linkRE else { return [] }

        let ns = html as NSString
        let links = linkRE.matches(in: html, range: NSRange(location: 0, length: ns.length))
        var snippets: [String] = []
        if let snipRE {
            snippets = snipRE.matches(in: html, range: NSRange(location: 0, length: ns.length))
                .map { stripTags(ns.substring(with: $0.range(at: 1))) }
        }
        for (i, m) in links.enumerated() {
            let href = ns.substring(with: m.range(at: 1))
            let title = stripTags(ns.substring(with: m.range(at: 2)))
            guard !title.isEmpty, title.count > 2 else { continue }
            // DDG wraps outbound URLs: //duckduckgo.com/l/?uddg=<urlencoded>
            var real = href
            if let r = href.range(of: "uddg=") {
                let rest = String(href[r.upperBound...])
                let enc = rest.components(separatedBy: "&").first ?? rest
                if let dec = enc.removingPercentEncoding { real = dec }
            }
            if real.hasPrefix("//") { real = "https:" + real }
            guard real.hasPrefix("http"),
                  !real.contains("duckduckgo.com/y.js") else { continue }
            let snippet = i < snippets.count ? snippets[i] : ""
            results.append(Result(title: title, url: real, snippet: snippet))
            if results.count >= 8 { break }
        }
        return results
    }

    private static func stripTags(_ s: String) -> String {
        var t = s.replacingOccurrences(of: #"<[^>]+>"#, with: "",
                                       options: .regularExpression)
        t = t.replacingOccurrences(of: #"&amp;"#, with: "&")
        t = t.replacingOccurrences(of: #"&quot;"#, with: "\"")
        t = t.replacingOccurrences(of: #"&#x27;|&apos;|&#39;"#, with: "'",
                                   options: .regularExpression)
        t = t.replacingOccurrences(of: #"&lt;"#, with: "<")
        t = t.replacingOccurrences(of: #"&gt;"#, with: ">")
        return t.replacingOccurrences(of: #"\s+"#, with: " ",
                                      options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
