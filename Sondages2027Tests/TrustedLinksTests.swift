import Foundation
import Testing
@testable import Sondages2027

struct TrustedLinksTests {
    private func sanitize(_ string: String) -> String? {
        TrustedLinks.sanitize(URL(string: string), allowing: TrustedLinks.pollDomains)?.absoluteString
    }

    @Test func keepsKnownSitesOverHTTPS() {
        #expect(sanitize("https://www.commission-des-sondages.fr/notices/a.pdf") == "https://www.commission-des-sondages.fr/notices/a.pdf")
        #expect(sanitize("https://www.ifopgroup.com/x") == "https://www.ifopgroup.com/x")
        #expect(sanitize("https://odoxa.fr/") == "https://odoxa.fr/")
    }

    @Test func upgradesHTTP() {
        #expect(sanitize("http://www.commission-des-sondages.fr/a.pdf?x=1") == "https://www.commission-des-sondages.fr/a.pdf?x=1")
    }

    @Test(arguments: [
        "https://evil.example/notice.pdf",
        "https://commission-des-sondages.fr.evil.example/a.pdf",   // trusted name as a prefix
        "https://evilcommission-des-sondages.fr/a.pdf",            // trusted name as a suffix, no dot
        "https://user:pass@www.ifopgroup.com/",                    // credentials
        "https://www.ifopgroup.com:8443/",                         // unusual port
        "javascript:alert(1)",
        "ftp://www.ifopgroup.com/file",
        "file:///etc/passwd",
    ])
    func dropsAnythingElse(_ link: String) {
        #expect(sanitize(link) == nil)
    }

    @Test func dropsMissingLink() {
        #expect(TrustedLinks.sanitize(nil, allowing: TrustedLinks.pollDomains) == nil)
    }

    @Test func sourceLinkMustBeWikipedia() {
        let wikipedia = URL(string: "https://fr.wikipedia.org/wiki/Liste")!
        #expect(TrustedLinks.sanitize(wikipedia, allowing: TrustedLinks.sourceDomains) == wikipedia)
        #expect(TrustedLinks.sanitize(URL(string: "https://wikipedia.org.evil.example/")!, allowing: TrustedLinks.sourceDomains) == nil)
    }

    /// The allow-list must cover every link in the real data, or the app would hide real notices.
    @Test func everyBundledLinkIsTrusted() throws {
        let dataset = try PollStore.loadBundledDataset()
        let dropped = dataset.polls.filter { $0.sourceURL != nil && $0.trustedSourceURL == nil }
        #expect(dropped.isEmpty, "Untrusted: \(Set(dropped.compactMap { $0.sourceURL?.host() }))")
        #expect(dataset.source?.trustedURL != nil)
    }
}
