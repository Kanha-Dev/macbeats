import Foundation

@main struct QRCTests {
    static func main() throws {
        func require(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else { fatalError(message) }
        }
        func xml(_ content: String) -> String {
            let escaped = content.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;")
            return "<?xml version=\"1.0\"?><QrcInfos><LyricInfo><Lyric_1 LyricContent=\"\(escaped)\"/></LyricInfo></QrcInfos>"
        }
        let original = "[ti:Original Demo][ar:Test Artist][offset:0]\n[0,800]Original Demo - Test Artist(0,800)\n[900,300]Lyrics by：Example(900,300)\n[2000,1800]Hello(2000,300), brave(2500,450) world!(3100,500)\n[5000,1500]夜(5000,300)に(5400,200)駆ける(5700,600)"
        let parsed = QRCLyricsParser.parse(xml(original))!
        require(parsed.metadata["ti"] == "Original Demo", "metadata")
        require(parsed.metadata["credittitle"] == "Original Demo - Test Artist", "credit evidence retained")
        require(parsed.lyrics.lines.count == 2 && parsed.lyrics.isWordSynced, "actual postfix words and credits")
        require(parsed.lyrics.lines[0].text == "Hello, brave world!", "punctuation and original spaces")
        require(parsed.lyrics.words[0].start == 2 && parsed.lyrics.words[1].start == 2.5, "absolute timing and real gap")
        require(parsed.lyrics.lines[1].text == "夜に駆ける", "CJK without inserted spaces")
        require(parsed.lyrics.lines[0].end == 3.8, "line source bounds retained")
        let held = QRCLyricsParser.parse(xml("[0,1000]Hold(0,1600)[1600,1000]On(1600,500)"))!
        require(held.lyrics.lines[0].end == 1.6 && held.lyrics.words[0].end == 1.6, "bounded held-note container repair")
        let tail = QRCLyricsParser.parse(xml("[0,1900]Hi(0,1000)[1500,1000]Bye(1500,500)"))!
        require(tail.lyrics.lines[0].end == 1.5 && tail.lyrics.words[0].end == 1, "trim only empty overlapping container tail")
        let phrase = QRCLyricsParser.parse(xml("[0,2000]One full phrase(0,2000)"))!
        require(!phrase.lyrics.isWordSynced && phrase.lyrics.words.count == 3, "phrase cue is explicitly an estimate")
        let titleLyric = QRCLyricsParser.parse(xml("[ti:Hello][ar:Test][0,1000]Hello(0,500)[1000,2000]Hello(1000,500)"))!
        require(titleLyric.lyrics.lines.count == 2, "a song title sung as lyric is retained")
        let remaster = QRCLyricsParser.parse(xml("[ti:Demo][ar:Test][0,1000]Demo (2011 Remaster) - Test(0,1000)[1000,1000]Go(1000,500)"))!
        require(remaster.metadata["credittitle"]?.contains("2011 Remaster") == true && remaster.lyrics.lines.count == 1, "credit-only edition information retained")
        let invalid = [
            "[offset:250][0,1000]Hi(0,500)",
            "[offset:NaN][0,1000]Hi(0,500)",
            "[ti:A][ti:B][0,1000]Hi(0,500)",
            "[0,1000]Hi(500,200) there(400,200)",
            "[0,1000]Hi(0,0)",
            "[1000,1000]Hi(0,200)",
            "[0,1000]Hi(0,5000)[5000,1000]Bye(5000,500)",
            "[0,1000]Hi(0,1500)",
            "[0,1000]Hi(0,1500)[1200,1000]Bye(1200,500)",
            "[0,2000]Hi(0,1500)[1000,1000]Bye(1000,500)",
            "[0,5000]Hi(0,500)[1000,1000]Bye(1000,500)",
            "[1000,1000]Hi(1000,500)[0,1000]Bye(0,500)",
            "[0,1000]Hi(0,500) unstamped",
            "[0,1000]Untimed whole line",
            "[0,1000]Hi(0,500)[999999999,1000]Late(999999999,500)",
            "[0,1000]" + String(repeating: "a", count: 257) + "(0,500)"
        ]
        for input in invalid { require(QRCLyricsParser.parse(xml(input)) == nil, "reject malformed/order/bounds/unknown offset: \(input.prefix(45))") }
        require(QRCLyricsParser.parse("<!DOCTYPE QrcInfos [<!ENTITY x SYSTEM 'file:///etc/passwd'>]>" + xml("[0,1000]Hi(0,500)")) == nil, "no external entities")
        require(QRCLyricsParser.parse(xml("[0,1000]Hi(0,500)") + "<broken>") == nil, "malformed XML")
        require(QRCLyricsParser.parse(String(repeating: "x", count: 500_001)) == nil, "bounded input")
        let duplicate = "<QrcInfos><Lyric_1 LyricContent=\"[0,1000]Hi(0,500)\"/><Lyric_2 LyricContent=\"[0,1000]Hi(0,500)\"/></QrcInfos>"
        require(QRCLyricsParser.parse(duplicate) == nil, "ambiguous lyric bodies rejected")
        for path in CommandLine.arguments.dropFirst() {
            let document = QRCLyricsParser.parse(try String(contentsOfFile: path, encoding: .utf8))!
            print("public fixture \(URL(fileURLWithPath: path).lastPathComponent): \(document.lyrics.lines.count) lines, \(document.lyrics.words.count) source cues, genuine words=\(document.lyrics.isWordSynced)")
        }
        print("PASS QRC postfix timing, XML normalization, credits, CJK, phrase honesty, bounds and hostile input")
    }
}
