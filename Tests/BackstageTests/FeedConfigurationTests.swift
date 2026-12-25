import Foundation
import Testing
import BackUpdater

struct FeedConfigurationTests {
    @Test func rejectIncompleteFeeds() {
        func valid(_ url: String, _ key: Data = Data(repeating: 1, count: 32)) -> Bool {
            Validation.feed(["SUFeedURL": url, "SUPublicEDKey": key.base64EncodedString()]) != nil
        }
        // Only parse the settings. This test never contacts a feed.
        let feed = "https://updates.unit-fixture.org/appcast.xml"
        #expect(valid(feed))
        #expect(!valid(feed, Data(repeating: 1, count: 31)))
        #expect(!valid(feed, Data(repeating: 0, count: 32)))
        for raw in ["http://updates.unit-fixture.org/appcast.xml", "https://example.com/appcast.xml",
                    "https://user@updates.unit-fixture.org/file", "https://updates.unit-fixture.org",
                    "https://127.0.0.1:65536/file", feed + "?query", feed + "#fragment"] {
            #expect(!valid(raw))
        }
    }
}
