import Foundation
import Testing
@testable import DockyCore

@Suite struct GiphyTests {
    private let key = "abcdefghijklmnopqrstuvwxyz012345"

    @Test func keysAreValidated() {
        #expect(GiphyAPI.normalizedKey("  \(key)\n") == key)
        #expect(GiphyAPI.normalizedKey("kurz") == nil)
        #expect(GiphyAPI.normalizedKey("abc def ghi jkl mno pqr stu") == nil)
        #expect(GiphyAPI.normalizedKey("") == nil)
    }

    @Test func onlyGiphyOverHttpsIsAllowed() {
        func allowed(_ text: String) -> Bool { GiphyAPI.isAllowed(URL(string: text)!) }
        #expect(allowed("https://api.giphy.com/v1/gifs/search"))
        #expect(allowed("https://media2.giphy.com/media/x/200w.gif"))
        #expect(!allowed("http://api.giphy.com/v1/gifs/search"))
        #expect(!allowed("https://giphy.com.evil.example/x.gif"))
        #expect(!allowed("https://evilgiphy.com/x.gif"))
        #expect(!allowed("https://user:pw@api.giphy.com/x"))
        #expect(!allowed("https://api.giphy.com:8443/x"))
    }

    @Test func searchRequestIsEncodedAndReadOnly() throws {
        let request = try #require(GiphyAPI.searchRequest(query: "Katze & Hund", key: key))
        #expect(request.httpMethod == "GET")
        let url = try #require(request.url)
        #expect(url.path == "/v1/gifs/search")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.first { $0.name == "q" }?.value == "Katze & Hund")
        #expect(items.first { $0.name == "api_key" }?.value == key)
        #expect(!url.absoluteString.contains("Katze &"))
    }

    @Test func emptyQueryShowsTrending() throws {
        let request = try #require(GiphyAPI.searchRequest(query: "  ", key: key))
        #expect(request.url?.path == "/v1/gifs/trending")
        #expect(request.url?.query?.contains("q=") == false)
    }

    @Test func resultsAreParsedAndForeignOnesSkipped() throws {
        let json = """
        {"data":[
          {"id":"a","title":"Tanz","images":{"fixed_width":{"url":"https://media1.giphy.com/a/200w.gif"},
            "fixed_width_still":{"url":"https://media1.giphy.com/a/200w_s.gif"}}},
          {"id":"b","title":"Fremd","images":{"fixed_width":{"url":"https://example.com/b.gif"}}},
          {"id":"c","images":{}},
          {"title":"ohne id"},
          {"id":7,"images":[]},
          null,
          {"id":"d","images":{"fixed_width":{"url":"https://media1.giphy.com/d/200w.gif"}}}
        ]}
        """
        let results = try GiphyAPI.parse(Data(json.utf8))
        #expect(results.map(\.id) == ["a", "d"])
        #expect(results[0].title == "Tanz")
        #expect(results[1].preview == results[1].download)
        #expect(throws: GiphyError.unavailable) { try GiphyAPI.parse(Data("{}".utf8)) }
        #expect(throws: GiphyError.unavailable) { try GiphyAPI.parse(Data("x".utf8)) }
    }

    @Test func statusCodesMapToErrors() {
        #expect(GiphyAPI.error(forStatus: 200) == nil)
        #expect(GiphyAPI.error(forStatus: 401) == .invalidKey)
        #expect(GiphyAPI.error(forStatus: 403) == .invalidKey)
        #expect(GiphyAPI.error(forStatus: 429) == .rateLimited)
        #expect(GiphyAPI.error(forStatus: 500) == .unavailable)
    }
}
