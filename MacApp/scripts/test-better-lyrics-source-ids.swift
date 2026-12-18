import Foundation

private enum SourceIDFailure: Error { case assertion(String) }
private final class PublicRequestProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var urls: [URL] = []
    static func reset() { lock.lock(); urls=[]; lock.unlock() }
    static func captured() -> [URL] { lock.lock(); defer { lock.unlock() }; return urls }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url=request.url!
        Self.lock.lock(); Self.urls.append(url); Self.lock.unlock()
        // Every request is intercepted; no service or user session is contacted.
        let response=HTTPURLResponse(url:url,statusCode:404,httpVersion:nil,headerFields:["Content-Type":"application/json"])!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:Data("{}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct BetterLyricsSourceIDTests {
    private struct Case { let source:String; let id:String?; let expectedYouTubeID:String? }
    private static func check(_ value:Bool,_ message:String) throws { guard value else { throw SourceIDFailure.assertion(message) } }
    static func main() async throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("better-lyrics-source-ids-"+UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let cases:[Case]=[
            .init(source:"youtube-music-chrome",id:"AbCdEfGhI03",expectedYouTubeID:"AbCdEfGhI03"),
            .init(source:"spotify-app",id:"spotify:track:3KkXRkHbMCARz0aVfEt68P",expectedYouTubeID:nil),
            .init(source:"spotify-chrome",id:"spotify:metadata:67def2f5",expectedYouTubeID:nil),
            .init(source:"apple-music-app",id:"apple-music:persistent:ABCDEF1234567890",expectedYouTubeID:nil),
            .init(source:"apple-music-chrome",id:"apple-music:song:1440876430",expectedYouTubeID:nil),
            .init(source:"missing-id",id:nil,expectedYouTubeID:nil),
            .init(source:"malformed-eleven-character-id",id:"AbCdEfGhI!3",expectedYouTubeID:nil)
        ]
        var rows:[[String:Any]]=[]; var checks=0
        for (index,fixture) in cases.enumerated() {
            PublicRequestProtocol.reset()
            let configuration=URLSessionConfiguration.ephemeral
            configuration.protocolClasses=[PublicRequestProtocol.self]
            configuration.urlCache=nil
            let provider=LyricsProvider(cacheDirectory:root.appendingPathComponent(String(index)),session:URLSession(configuration:configuration))
            let request=LyricsTrackRequest(title:"Signal & 色",artist:"Paper Moon, Guest",album:"Paint & Glass",duration:158.086,mediaID:fixture.id)
            let result=try await provider.lyrics(for:request,policy:.betterLyricsTTMLWords)
            try check(result == nil,"404 fixture must not fabricate a timeline");checks+=1
            let urls=PublicRequestProtocol.captured()
            let better=urls.filter { $0.host == "api.betterlyrics.org" && $0.path == "/getLyrics" }
            try check(better.count == 1,"Production publicTTMLLookup must issue exactly one Better Lyrics request for \(fixture.source)");checks+=1
            let items=URLComponents(url:better[0],resolvingAgainstBaseURL:false)!.queryItems!
            let actual=Dictionary(uniqueKeysWithValues:items.map { ($0.name,$0.value ?? "") })
            var expected=["s":"Signal & 色","a":"Paper Moon","al":"Paint & Glass","d":"158"]
            if let id=fixture.expectedYouTubeID { expected["videoId"]=id }
            try check(actual == expected,"Metadata parameters and optional YouTube ID must match exactly for \(fixture.source): \(actual)");checks+=1
            try check(items.count == expected.count,"No duplicate or blank videoId parameter may be sent");checks+=1
            try check(urls.allSatisfy { ["api.betterlyrics.org","lrclib.net","www.youtube.com"].contains($0.host ?? "") },"Only expected public provider requests may be issued");checks+=1
            rows.append(["source":fixture.source,"inputMediaID":fixture.id as Any? ?? NSNull(),"query":actual,"videoIDIncluded":actual["videoId"] != nil,"capturedRequestCount":urls.count])
            print("PASS \(fixture.source): videoId \(fixture.expectedYouTubeID == nil ? "omitted" : "preserved") and recording metadata retained")
        }
        let output=URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "build/music-better-lyrics-1.14.1",isDirectory:true)
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        let report:[String:Any]=["passed":true,"checks":checks,"cases":rows,"scope":"Production LyricsProvider public lookup via injected URLProtocol; all requests intercepted in temporary cache directories. No network, app, account, native host or playback state touched."]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("verification.json"))
        print("PASS \(checks) Better Lyrics source-ID checks")
    }
}
