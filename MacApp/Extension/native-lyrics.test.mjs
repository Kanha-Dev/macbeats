import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs/promises";
import vm from "node:vm";
import {normalizeNativeLyrics, normalizeSnapshot} from "./protocol.mjs";

const code = await fs.readFile(new URL("./native-lyrics.js", import.meta.url), "utf8");
const fixture = () => ({contents: {timedLyricsData: [
  {lyricLine: "First original phrase", cueRange: {startTimeMilliseconds: "1200", endTimeMilliseconds: "2400"}},
  {lyricLine: "Second original phrase", cueRange: {startTimeMilliseconds: "4000", endTimeMilliseconds: "5100"}}
]}});
function harness(extra = {}) {
  const context = vm.createContext({TextEncoder, URL, Date, AbortController, setTimeout, clearTimeout,
    location: {origin: "https://music.youtube.com"}, ...extra});
  vm.runInContext(code, context);
  return context.MacBeatsNativeYouTubeLyrics;
}
test("native cues keep actual millisecond boundaries and untimed text stays untimed", () => {
  const helper = harness(), result = helper.parse(fixture());
  assert.equal(result.status, "timed");
  assert.equal(result.lines[0].startMilliseconds, 1200);
  assert.equal(result.lines[0].endMilliseconds, 2400);
  assert.equal(result.lines[1].startMilliseconds, 4000);
  assert.equal(helper.parse({musicDescriptionShelfRenderer: {description: {runs: [{text: "Original untimed phrase"}]}}}).status, "untimed");
  assert.equal(helper.parse({}).status, "unavailable");
  for (const change of [{cueRange: undefined}, {cueRange: {startTimeMilliseconds: "bad", endTimeMilliseconds: 2400}},
    {cueRange: {startTimeMilliseconds: 2500, endTimeMilliseconds: 2400}}]) {
    const value = fixture(); Object.assign(value.contents.timedLyricsData[0], change);
    const parsed = helper.parse(value); assert.equal(parsed.status, "untimed"); assert.equal(parsed.lines.length, 0);
  }
  const reversed = fixture(); reversed.contents.timedLyricsData.reverse();
  assert.equal(helper.parse(reversed).status, "untimed");
});
test("normal web next request binds exact video and preserves the current web context", async () => {
  const requests = [], original = {client: {clientName: "WEB_REMIX", clientVersion: "fixture-version"}};
  const helper = harness({ytcfg: {get: name => name === "INNERTUBE_CONTEXT" ? original : undefined},
    fetch: async (url, options) => {
      requests.push({url, options, body: JSON.parse(options.body)});
      return {ok: true, text: async () => JSON.stringify(requests.length === 1
        ? {tabs: [{endpoint: {browseEndpoint: {browseId: "MPLYt-exact", params: "fixture"}}}]} : fixture())};
    }});
  assert.equal((await helper.load("exact-video", new AbortController().signal)).status, "timed");
  assert.equal(requests.length, 2);
  assert.equal(requests[0].body.videoId, "exact-video");
  assert.equal(requests[1].body.browseId, "MPLYt-exact");
  assert.equal(requests[1].body.context.client.clientName, "WEB_REMIX");
  assert.equal(requests[1].options.credentials, "same-origin");
  assert.equal(original.client.clientName, "WEB_REMIX");
});
test("native observer aborts previous-track work and never publishes an ad response", async () => {
  const responses = [], pending = [];
  const helper = harness({ytcfg: {get: name => name === "INNERTUBE_CONTEXT" ? {client: {clientName: "WEB_REMIX"}} : undefined},
    fetch: (url, options) => new Promise(resolve => pending.push({resolve, signal: options.signal}))});
  const observe = helper.createObserver(value => responses.push(value));
  const snapshot = {mediaId: "first", documentID: "doc", sequence: 1, connected: true};
  observe(snapshot); observe({...snapshot, sequence: 2});
  assert.equal(pending.length, 1);
  observe({...snapshot, mediaId: "second", sequence: 3});
  assert.equal(pending[0].signal.aborted, true);
  observe({...snapshot, mediaId: "second", sequence: 4, isAdvertisement: true});
  assert.equal(pending[1].signal.aborted, true);
  for (const task of pending) task.resolve({ok: true, text: async () => "{}"});
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(responses.length, 0);
});
test("exact native rendered cues take priority over an untimed normal-web response",async()=>{
  const data={browseId:"MPLYt-exact",...fixture()};let requests=0;
  const helper=harness({ytcfg:{get:name=>name==="INNERTUBE_CONTEXT"?{client:{clientName:"WEB_REMIX"}}:undefined},
    document:{querySelector:selector=>selector==="#movie_player"?{getVideoData:()=>({video_id:"video"})}:{data}},
    fetch:async()=>({ok:true,text:async()=>JSON.stringify(++requests===1?{browseEndpoint:{browseId:"MPLYt-exact"}}
      :{musicDescriptionShelfRenderer:{description:{simpleText:"Original plain fixture"}}})})});
  const result=await helper.load("video",new AbortController().signal);
  assert.equal(result.status,"timed");assert.equal(result.lines[1].startMilliseconds,4000);
  data.browseId="MPLYt-other";requests=0;
  assert.equal((await helper.load("video",new AbortController().signal)).status,"untimed","Unbound renderer must never override exact-video plain text");
});
test("a later exact native renderer upgrades untimed lyrics without network polling or stale-track publication",async()=>{
  let now=100,requests=0,data=null;const published=[];
  const helper=harness({Date:{now:()=>now*1000},ytcfg:{get:name=>name==="INNERTUBE_CONTEXT"?{client:{clientName:"WEB_REMIX"}}:undefined},
    document:{querySelector:selector=>selector==="#movie_player"?{getVideoData:()=>({video_id:"video"})}:{data}},
    fetch:async()=>({ok:true,text:async()=>JSON.stringify(++requests%2===1?{browseEndpoint:{browseId:"MPLYt-exact"}}
      :{musicDescriptionShelfRenderer:{description:{simpleText:"Original plain fixture"}}})})});
  const observe=helper.createObserver(value=>published.push(value));
  const source={mediaId:"video",documentID:"doc",sequence:1,connected:true};
  observe(source);await new Promise(resolve=>setImmediate(resolve));
  assert.deepEqual(published.map(value=>value.status),["untimed"]);assert.equal(requests,2);
  data={browseId:"MPLYt-other",...fixture()};now=102;observe({...source,sequence:2});await new Promise(resolve=>setImmediate(resolve));
  assert.equal(published.length,1,"Wrong native renderer must not upgrade");
  data.browseId="MPLYt-exact";now=104;observe({...source,sequence:3});await new Promise(resolve=>setImmediate(resolve));
  assert.deepEqual(published.map(value=>value.status),["untimed","timed"]);assert.equal(published[1].sourceSequence,3);
  assert.equal(published[1].lines[0].endMilliseconds,2400);assert.equal(requests,2);
  now=106;observe({...source,sequence:4});assert.equal(published.length,2,"No duplicate timed revision");
  observe({...source,sequence:5,isAdvertisement:true});now=108;observe({...source,mediaId:"other",sequence:6});
  await new Promise(resolve=>setImmediate(resolve));
  assert.ok(!published.some(value=>value.mediaId==="other"&&value.status==="timed"));
});
test("in-flight untimed browse cannot downgrade a bound timed DOM publication",async()=>{
  let now=100,pendingBrowse;const published=[];
  const data={browseId:"MPLYt-exact",...fixture()};
  const helper=harness({Date:{now:()=>now*1000},ytcfg:{get:name=>name==="INNERTUBE_CONTEXT"?{client:{clientName:"WEB_REMIX"}}:undefined},
    document:{querySelector:selector=>selector==="#movie_player"?{getVideoData:()=>({video_id:"video"})}:{data}},
    fetch:async url=>url.includes("/next")?{ok:true,text:async()=>JSON.stringify({browseEndpoint:{browseId:"MPLYt-exact"}})}
      :new Promise(resolve=>{pendingBrowse=resolve;})});
  const observe=helper.createObserver(value=>published.push(value)),source={mediaId:"video",documentID:"doc",sequence:1,connected:true};
  observe(source);await new Promise(resolve=>setImmediate(resolve));
  now=102;observe({...source,sequence:2});await new Promise(resolve=>setImmediate(resolve));
  assert.deepEqual(published.map(value=>value.status),["timed"]);
  pendingBrowse({ok:true,text:async()=>JSON.stringify({musicDescriptionShelfRenderer:{description:{simpleText:"Original plain fixture"}}})});
  await new Promise(resolve=>setImmediate(resolve));
  assert.deepEqual(published.map(value=>value.status),["timed"]);
});
test("late native DOM checks are bounded per track and launch no extra network requests",async()=>{
  let now=100,requests=0,rendererReads=0;const published=[];
  const helper=harness({Date:{now:()=>now*1000},ytcfg:{get:name=>name==="INNERTUBE_CONTEXT"?{client:{clientName:"WEB_REMIX"}}:undefined},
    document:{querySelector:selector=>selector==="#movie_player"?{getVideoData:()=>({video_id:"video"})}:(rendererReads++,{data:null})},
    fetch:async()=>({ok:true,text:async()=>JSON.stringify(++requests===1?{browseEndpoint:{browseId:"MPLYt-exact"}}
      :{musicDescriptionShelfRenderer:{description:{simpleText:"Original plain fixture"}}})})});
  const observe=helper.createObserver(value=>published.push(value)),source={mediaId:"video",documentID:"doc",sequence:1,connected:true};
  observe(source);await new Promise(resolve=>setImmediate(resolve));
  for(let i=1;i<=1000;i++){now=100+i*2;observe({...source,sequence:i+1});}
  assert.equal(requests,2);assert.equal(rendererReads,91);assert.equal(published.length,1);
});
test("native transport rejects stale, wrong recording/document/sequence, ads, and fabricated cue windows", () => {
  const snapshot = normalizeSnapshot({mediaId: "video", title: "Original song", artist: "Test artist", paused: true,
    documentID: "doc", sequence: 20, duration: 100, pageURL: "https://music.youtube.com/watch?v=video", sampledAt: 100}, 7, 100);
  const entry = {snapshot, trackStartSequence: 10};
  const payload = {protocolVersion: 1, mediaId: "video", documentID: "doc", sourceSequence: 15, capturedAt: 100,
    revision: "fixture", status: "timed", lines: [{text: "Original phrase", startMilliseconds: 1000, endMilliseconds: 2500}]};
  const valid = normalizeNativeLyrics(payload, entry, 100);
  assert.equal(valid.tabId, 7); assert.equal(valid.lines[0].endMilliseconds, 2500);
  for (const change of [{mediaId: "cover"}, {documentID: "previous"}, {sourceSequence: 9}, {sourceSequence: 21},
    {capturedAt: 94}, {capturedAt: 102}, {status: "untimed"}, {lines: [{text: "x", startMilliseconds: 1000, endMilliseconds: 103000}]}]) {
    assert.equal(normalizeNativeLyrics({...payload, ...change}, entry, 100), null);
  }
  assert.equal(normalizeNativeLyrics(payload, {snapshot: {...snapshot, isAdvertisement: true}, trackStartSequence: 10}, 100), null);
  assert.equal(normalizeNativeLyrics({...payload, status: "untimed", lines: []}, entry, 100).status, "untimed");
});

test("native plain Japanese text, mixed script, stanza spacing and actual source attribution survive intact",()=>{
  const helper=harness(),text="青い風と Tokyo の朝\n\n「明日へ」走ろう、君と！";
  const parsed=helper.parse({musicDescriptionShelfRenderer:{description:{runs:[{text}]},footer:{runs:[{text:"Source: LyricFind"}]}}});
  assert.equal(parsed.status,"untimed");assert.equal(parsed.plainLines.join("\n"),text);
  assert.equal(parsed.attribution,"Source: LyricFind");assert.deepEqual(Array.from(parsed.lines),[]);
  const snapshot=normalizeSnapshot({title:"Original Japanese fixture",artist:"Test",mediaId:"video",documentID:"doc",sequence:1,paused:true,pageURL:"https://music.youtube.com/watch?v=video",sampledAt:100},7,100);
  const packet=normalizeNativeLyrics({...parsed,protocolVersion:1,mediaId:"video",documentID:"doc",sourceSequence:1,capturedAt:100,revision:"original"},{snapshot,trackStartSequence:1},100);
  assert.equal(packet.plainLines.join("\n"),text);assert.equal(packet.attribution,"Source: LyricFind");
  assert.equal(normalizeNativeLyrics({...packet,plainLines:["x".repeat(2001)]},{snapshot,trackStartSequence:1},100),null);
  const partial=fixture();delete partial.contents.timedLyricsData[0].cueRange;
  assert.equal(helper.parse(partial).plainLines[0],"First original phrase","Partial timestamps must retain available native text");
});

test("native DOM fallback requires exact current video AND native browse identity",()=>{
  const data={browseId:"MPLYt-exact",musicDescriptionShelfRenderer:{description:{simpleText:"原文の歌詞"},footer:{simpleText:"Source: Musixmatch"}}};
  const helper=harness({document:{querySelector:selector=>selector==="#movie_player"?{getVideoData:()=>({video_id:"video"})}:{data}}});
  assert.equal(helper.fromNativeDOM("MPLYt-exact","video").plainLines[0],"原文の歌詞");
  assert.equal(helper.fromNativeDOM("MPLYt-previous","video"),null);
  assert.equal(helper.fromNativeDOM("MPLYt-exact","different-video"),null);
  data.videoId="video";
  assert.equal(helper.fromNativeDOM(null,"video").plainLines[0],"原文の歌詞","An explicitly video-bound native renderer can recover a missing next response");
});

test("worker delivers native result after source, deduplicates heartbeat revisions, rejects old-track data and validates optional style", async () => {
  const previousChrome = globalThis.chrome, previousInterval = globalThis.setInterval;
  const handlers = {}, sent = [];
  const nativePort = {onMessage: {addListener: value => {handlers.nativeMessage = value;}}, onDisconnect: {addListener: value => {handlers.disconnect = value;}}, postMessage: value => sent.push(value)};
  globalThis.chrome = {runtime: {id: "native-test", connectNative: () => nativePort,
    onMessage: {addListener: value => {handlers.message = value;}}}, tabs: {
      onRemoved: {addListener: value => {handlers.removed = value;}}, onUpdated: {addListener() {}}},
    action: {setBadgeText() {}, setBadgeBackgroundColor() {}}};
  globalThis.setInterval = () => {};
  const sender = {id: "native-test", frameId: 0, documentId: "doc", tab: {id: 7}, url: "https://music.youtube.com/watch?v=video"};
  const source = {mediaId: "video", title: "Original song", artist: "Test", documentID: "doc", sequence: 10,
    duration: 100, paused: true, pageURL: sender.url, sampledAt: Date.now() / 1000};
  const payload = {protocolVersion: 1, mediaId: "video", documentID: "page-generated-uuid", sourceSequence: 10,
    capturedAt: Date.now() / 1000, revision: "one", status: "timed", lines: [{text: "Original test", startMilliseconds: 1000, endMilliseconds: 2000}]};
  try {
    await import(`./worker.mjs?native-test=${Date.now()}`);
    handlers.message({type: "playback", snapshot: source}, sender);
    handlers.message({type: "nativeYouTubeLyrics", payload}, sender);
    assert.equal(sent[0].source, "youtube-music-chrome");
    assert.equal(sent[1].type, "nativeYouTubeLyrics");
    assert.equal(sent[1].sourceSequence, 10);
    assert.equal(sent[1].documentID, "doc", "Native cue and source must use Chrome document namespace");
    handlers.nativeMessage({ok: true, nativeLyricsRevision: "one", mediaId: "video", tabId: 7, documentID: "doc", sourceSequence: 10});
    handlers.message({type: "nativeYouTubeLyrics", payload}, sender);
    handlers.message({type: "playback", snapshot: {...source, sequence: 11}}, sender);
    assert.equal(sent.filter(value => value.type === "nativeYouTubeLyrics").length, 1);
    const delayed = {...payload, revision: "delayed", sourceSequence: 11};
    handlers.message({type: "nativeYouTubeLyrics", payload: delayed}, sender);
    assert.equal(sent.filter(value => value.type === "nativeYouTubeLyrics").length, 2);
    handlers.message({type: "playback", snapshot: {...source, sequence: 12, mediaId: "other"}}, sender);
    handlers.message({type: "playback", snapshot: {...source, sequence: 13}}, sender);
    handlers.message({type: "nativeYouTubeLyrics", payload}, sender);
    assert.equal(sent.filter(value => value.type === "nativeYouTubeLyrics").length, 2);
    // An ACK for old A after A→B→A must not suppress the current A result.
    handlers.nativeMessage({ok: true, nativeLyricsRevision: "delayed", mediaId: "video", tabId: 7, documentID: "doc", sourceSequence: 11});
    handlers.message({type: "nativeYouTubeLyrics", payload: {...delayed, sourceSequence: 13}}, sender);
    const currentCues = sent.filter(value => value.type === "nativeYouTubeLyrics");
    assert.equal(currentCues.length, 3); assert.equal(currentCues.at(-1).sourceSequence, 13);
    let reply;
    handlers.message({type: "lyricsPreference", mode: "macBeats", style: "Simple"}, sender, value => {reply = value;});
    assert.equal(reply.ok, true); assert.equal(sent.at(-1).style, "Simple");
    const count = sent.length;
    handlers.message({type: "lyricsPreference", mode: "macBeats", style: "Unknown"}, sender, () => {});
    assert.equal(sent.length, count);
    handlers.removed(7); assert.equal(sent.at(-1).connected, false);
  } finally { globalThis.chrome = previousChrome; globalThis.setInterval = previousInterval; }
});

test("native delivery retries after old-paused reconnect rejection and a fresh same-track sample", async () => {
  const previousChrome = globalThis.chrome, previousInterval = globalThis.setInterval;
  const previousPerformance = globalThis.performance, previousDate = Date.now;
  let wall = 1000, monotonic = 100, timer, latest;
  const sent = [], handlers = {};
  globalThis.chrome = {runtime: {id: "native-reconnect", connectNative: () => {
    const port = {onMessage: {addListener: value => {port.message = value;}}, onDisconnect: {addListener: value => {port.disconnect = value;}},
      postMessage: value => sent.push(value)}; latest = port; return port;
  }, onMessage: {addListener: value => {handlers.message = value;}}}, tabs: {onRemoved: {addListener() {}}, onUpdated: {addListener() {}}},
    action: {setBadgeText() {}, setBadgeBackgroundColor() {}}};
  globalThis.setInterval = callback => {timer = callback;};
  Object.defineProperty(globalThis, "performance", {value: {now: () => monotonic * 1000}, configurable: true});
  Date.now = () => wall * 1000;
  const sender = {id: "native-reconnect", frameId: 0, documentId: "chrome-doc", tab: {id: 7}, url: "https://music.youtube.com/watch?v=video"};
  const source = {mediaId: "video", title: "Original test", artist: "Artist", sequence: 10, paused: true, duration: 100,
    pageURL: sender.url, documentID: "page-doc", sampledAt: wall};
  const payload = {protocolVersion: 1, mediaId: "video", documentID: "page-doc", sourceSequence: 10, capturedAt: wall,
    revision: "original", status: "timed", lines: [{text: "Original phrase", startMilliseconds: 1000, endMilliseconds: 2000}]};
  try {
    await import(`./worker.mjs?reconnect-test=${wall}`);
    handlers.message({type: "playback", snapshot: source}, sender);
    handlers.message({type: "nativeYouTubeLyrics", payload}, sender);
    latest.message({ok: true, nativeLyricsRevision: "original", tabId: 7, mediaId: "video", documentID: "chrome-doc", sourceSequence: 10});
    latest.disconnect(); wall += 6; monotonic += 6; timer();
    assert.equal(sent.filter(value => value.type === "nativeYouTubeLyrics").length, 2);
    latest.message({ok: false, error: "invalid-native-lyrics"});
    timer(); assert.equal(sent.filter(value => value.type === "nativeYouTubeLyrics").length, 2);
    handlers.message({type: "playback", snapshot: {...source, sequence: 11, sampledAt: wall}}, sender);
    const cues = sent.filter(value => value.type === "nativeYouTubeLyrics");
    assert.equal(cues.length, 3); assert.equal(cues.at(-1).sourceSequence, 11);
    assert.equal(cues.at(-1).capturedAt, 1000, "Static cue capture time must remain original");
    latest.message({ok: true, nativeLyricsRevision: "original", tabId: 7, mediaId: "video", documentID: "chrome-doc", sourceSequence: 11});
    timer(); assert.equal(sent.filter(value => value.type === "nativeYouTubeLyrics").length, 3);
  } finally {
    globalThis.chrome = previousChrome; globalThis.setInterval = previousInterval; Date.now = previousDate;
    Object.defineProperty(globalThis, "performance", {value: previousPerformance, configurable: true});
  }
});
