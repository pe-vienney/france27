import Foundation

/// Links in the feed come from Wikipedia, which anyone can edit. Before showing one, the app
/// checks it points to a known site, so a vandalised page can't slip a phishing link into the
/// app as a poll's "source". Keep the list in sync with `TRUSTED_LINK_DOMAINS` in
/// `scripts/fetch_wikipedia_polls.py`.
enum TrustedLinks {
    /// Official poll notices and the pollsters' own sites.
    static let pollDomains: Set<String> = [
        "commission-des-sondages.fr",
        "cluster17.com", "elabe.fr", "harris-interactive.fr", "ifop.com", "ifopgroup.com", "ipsos.com",
        "odoxa.fr", "opinion-way.com", "veriangroup.com", "yougov.com",
    ]
    /// Where the data itself comes from.
    static let sourceDomains: Set<String> = ["wikipedia.org"]

    /// The link over https if it points to one of `domains` (or a subdomain), otherwise nil.
    static func sanitize(_ url: URL?, allowing domains: Set<String>) -> URL? {
        guard let url,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              components.user == nil, components.password == nil, components.port == nil,
              let host = components.host?.lowercased(),
              domains.contains(where: { host == $0 || host.hasSuffix("." + $0) })
        else { return nil }
        components.scheme = "https"
        components.host = host
        return components.url
    }
}

extension Poll {
    /// `sourceURL`, if it's safe to show (see `TrustedLinks`).
    var trustedSourceURL: URL? { TrustedLinks.sanitize(sourceURL, allowing: TrustedLinks.pollDomains) }
}

extension DataSource {
    /// `url`, if it's safe to show (see `TrustedLinks`).
    var trustedURL: URL? { TrustedLinks.sanitize(url, allowing: TrustedLinks.sourceDomains) }
}
