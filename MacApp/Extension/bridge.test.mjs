import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs/promises";
import vm from "node:vm";
const pageControlsSource=await fs.readFile(new URL("./page-controls.js",import.meta.url),"utf8");

test("page probe reads actual media clock, media events, metadata, ads, and replacements", async () => {
  const messages = [];
  const listeners = new Map();
  const eventListeners = new Map();
  const video = {
    currentTime: 12.4, duration: 190, playbackRate: 1.25, paused: false, ended: false, seeking: false, readyState: 4,
    addEventListener: (name, listener) => eventListeners.set(name, listener),
    removeEventListener: name => eventListeners.delete(name)
  };
  let currentMedia = video;
  let ad = false;
  let interval;
  let monotonic = 100;
  const player = {classList: {contains: name => ad && name === "ad-showing"}, getVideoData: () => ({video_id: "current-id"})};
  const window = {
    postMessage: message => messages.push(message),
    addEventListener: (name, listener) => listeners.set(name, listener)
  };
  const document = {
    querySelector: selector => {
      if (selector === "ytmusic-player video") return currentMedia;
      if (selector === "#movie_player") return player;
      if (selector.includes(".title")) return {textContent: "Current title"};
      if (selector.includes(".byline")) return {textContent: "Current artist"};
      return null;
    },
    addEventListener: (name, listener) => listeners.set(name, listener)
  };
  vm.runInNewContext(pageControlsSource+"\n"+await fs.readFile(new URL("./probe.js", import.meta.url), "utf8"), {
    window, document,
    navigator: {mediaSession: {metadata: {title: "Fallback", artist: "Fallback artist", album: "Album", artwork: [{src: "https://lh3.googleusercontent.com/art"}]}}},
    location: {href: "https://music.youtube.com/watch?v=preceding-id", origin: "https://music.youtube.com"},
    HTMLMediaElement: {HAVE_FUTURE_DATA: 3},
    URL, Date, performance: {now: () => monotonic}, setInterval: callback => { interval = callback; }
  });
  let snapshot = messages.at(-1).snapshot;
  assert.equal(snapshot.position, 12.4);
  assert.equal(snapshot.title, "Current title");
  assert.equal(snapshot.artist, "Current artist");
  assert.equal(snapshot.mediaId, "current-id");
  assert.equal(snapshot.playbackRate, 1.25);
  assert.equal(snapshot.buffering, false);
  assert.equal(snapshot.sampleMonotonic, 0.1);
  assert.equal(snapshot.sampledAt, snapshot.observedAt);
  assert.equal(typeof snapshot.documentID, "string");
  const initialRevision = snapshot.clockRevision;

  eventListeners.get("waiting")({type: "waiting"});
  assert.equal(messages.at(-1).snapshot.buffering, true);
  eventListeners.get("playing")({type: "playing"});
  assert.equal(messages.at(-1).snapshot.buffering, false);
  video.currentTime = 95;
  monotonic = 200;
  eventListeners.get("seeked")({type: "seeked"});
  assert.equal(messages.at(-1).snapshot.position, 95);
  assert.ok(messages.at(-1).snapshot.clockRevision > initialRevision);
  assert.equal(messages.at(-1).snapshot.sampleMonotonic, 0.2);
  ad = true;
  interval();
  assert.equal(messages.at(-1).snapshot.isAdvertisement, true);
  currentMedia = {...video, currentTime: 0, paused: true};
  interval();
  assert.equal(messages.at(-1).snapshot.position, 0);
  assert.equal(messages.at(-1).snapshot.paused, true);
  listeners.get("pagehide")();
  assert.equal(messages.at(-1).snapshot.connected, false);
});

test("worker rejects foreign senders and does not republish old samples on timers or paused-tab messages", async () => {
  const previousChrome = globalThis.chrome;
  const previousInterval = globalThis.setInterval;
  const handlers = {};
  const sent = [];
  let timer;
  const nativePort = {
    onMessage: {addListener: callback => { handlers.nativeMessage = callback; }},
    onDisconnect: {addListener: callback => { handlers.nativeDisconnect = callback; }},
    postMessage: message => sent.push(message)
  };
  globalThis.chrome = {
    runtime: {
      id: "test-extension",
      connectNative: name => { assert.equal(name, "com.local.verciclone.bridge"); return nativePort; },
      onMessage: {addListener: callback => { handlers.message = callback; }}
    },
    tabs: {
      onRemoved: {addListener: callback => { handlers.removed = callback; }},
      onUpdated: {addListener: callback => { handlers.updated = callback; }}
    },
    action: {setBadgeText() {}, setBadgeBackgroundColor() {}}
  };
  globalThis.setInterval = callback => { timer = callback; };
  try {
    await import(`./worker.mjs?test=${Date.now()}`);
    const snapshot = {title: "Current song", artist: "Artist", position: 12, duration: 200, paused: false, pageURL: "https://music.youtube.com/watch?v=a", sequence: 1};
    const sender = tabId => ({id: "test-extension", frameId: 0, tab: {id: tabId}, url: "https://music.youtube.com/watch?v=a"});
    handlers.message({type: "playback", snapshot}, {...sender(1), url: "https://attacker.example"});
    assert.equal(sent.length, 0);
    handlers.message({type: "playback", snapshot}, {...sender(1), frameId: 3});
    assert.equal(sent.length, 0);
    handlers.message({type: "playback", snapshot}, sender(1));
    assert.equal(sent.length, 1);
    assert.equal(sent[0].tabId, 1);
    timer();
    assert.equal(sent.length, 1);
    handlers.message({type: "playback", snapshot: {...snapshot, paused: true}}, sender(2));
    assert.equal(sent.length, 1);
    handlers.message({type: "playback", snapshot: {...snapshot, sequence: 2, position: 13}}, sender(1));
    assert.equal(sent.length, 2);
    assert.equal(sent[1].position, 13);
    handlers.removed(1);
    assert.equal(sent.at(-1).tabId, 2);
    assert.equal(sent.at(-1).paused, true);
    handlers.removed(2);
    assert.equal(sent.at(-1).connected, false);
    assert.equal(sent.at(-1).event, "disconnected");
  } finally {
    globalThis.chrome = previousChrome;
    globalThis.setInterval = previousInterval;
  }
});

test("worker leases a paused document without resampling and invalidates expiry, transitions and tab close", async () => {
  const previousChrome = globalThis.chrome, previousInterval = globalThis.setInterval;
  const previousPerformance = globalThis.performance, previousDateNow = Date.now;
  let monotonic = 100, wall = 1000, timer;
  const handlers = {}, sent = [];
  const nativePort = {onMessage: {addListener() {}}, onDisconnect: {addListener() {}}, postMessage: value => sent.push(value)};
  globalThis.chrome = {
    runtime: {id: "test-extension", connectNative: () => nativePort, onMessage: {addListener: value => { handlers.message = value; }}},
    tabs: {onRemoved: {addListener: value => { handlers.removed = value; }}, onUpdated: {addListener: value => { handlers.updated = value; }}},
    action: {setBadgeText() {}, setBadgeBackgroundColor() {}}
  };
  globalThis.setInterval = callback => { timer = callback; };
  Object.defineProperty(globalThis, "performance", {value: {now: () => monotonic*1000}, configurable: true});
  Date.now = () => wall*1000;
  const sender = {id: "test-extension", frameId: 0, tab: {id: 1}, url: "https://music.youtube.com/watch?v=a", documentId: "document-a"};
  const advance = seconds => { monotonic += seconds; wall += seconds; };
  const publish = overrides => handlers.message({type: "playback", snapshot: {title: "Paused song", artist: "Artist", position: 40,
    duration: 200, paused: true, documentID: "document-a", sequence: 1, pageURL: sender.url, sampledAt: wall, ...overrides}}, sender);
  const playback = () => sent.filter(value => !value.type);
  const leases = () => sent.filter(value => value.type === "pausedKeepalive");
  try {
    await import(`./worker.mjs?paused-lease-test=${Math.random()}`);
    publish(); advance(60); timer();
    assert.equal(playback().length, 1);
    assert.equal(playback()[0].sampledAt, 1000);
    assert.deepEqual(leases().at(-1), {type: "pausedKeepalive", tabId: 1, documentID: "document-a", sequence: 1, publishedAt: 1060});
    assert.equal("position" in leases().at(-1), false);
    assert.equal("sampledAt" in leases().at(-1), false);
    advance(2); timer();
    assert.equal(leases().length, 2);
    assert.equal(playback().length, 1);
    publish({sequence: 2, position: 90});
    assert.equal(playback().at(-1).position, 90);
    publish({sequence: 3, paused: false});
    const leaseCount = leases().length;
    advance(6); timer();
    assert.equal(leases().length, leaseCount);
    assert.equal(playback().at(-1).connected, false);
    publish({sequence: 4}); advance(89.9); timer();
    assert.equal(leases().at(-1).sequence, 4);
    advance(0.1); timer();
    assert.equal(playback().at(-1).connected, false);
    assert.equal(playback().at(-1).event, "disconnected");
    publish({sequence: 5}); advance(60); timer(); handlers.removed(1);
    assert.equal(playback().at(-1).connected, false);
    publish({sequence: 6}); advance(60); timer();
    publish({sequence: 7, connected: false, event: "pagehide"});
    assert.equal(playback().at(-1).connected, false);
    for (const flag of ["buffering", "isAdvertisement"]) {
      publish({sequence: flag === "buffering" ? 8 : 9, [flag]: true});
      const before = leases().length;
      advance(6); timer();
      assert.equal(leases().length, before);
      assert.equal(playback().at(-1).connected, false);
    }
  } finally {
    globalThis.chrome = previousChrome; globalThis.setInterval = previousInterval;
    Object.defineProperty(globalThis, "performance", {value: previousPerformance, configurable: true}); Date.now = previousDateNow;
  }
});

test("page controls seek and toggle playback once, and reject expired or mismatched tracks", async () => {
  const messages = [];
  const listeners = new Map();
  let nextClicks = 0;
  let previousClicks = 0, currentTitle="Song";
  const video = {
    currentTime: 30, duration: 200, playbackRate: 1, paused: false, ended: false, readyState: 4,
    addEventListener() {}, removeEventListener() {},
    async play() { this.paused = false; }, pause() { this.paused = true; }
  };
  const button = callback => ({disabled: false, getAttribute: () => null, click: callback});
  const controlRoot={querySelector:selector=>selector.includes("next-button")?button(()=>{nextClicks++;currentTitle="Next song "+nextClicks;}):selector.includes("previous-button")?button(()=>{previousClicks++;currentTitle="Previous song "+previousClicks;}):null};
  const window = {postMessage: value => messages.push(value), addEventListener: (name, callback) => listeners.set(name, callback)};
  const document = {
    addEventListener() {},
    querySelector: selector => {
      if (selector === "ytmusic-player video") return video;
      if (selector === "#movie_player") return {classList: {contains: () => false}, getVideoData: () => ({video_id: "track-a"})};
      if (selector === "ytmusic-player-bar") return controlRoot;
      if (selector.includes("next-button")) return button(() => { nextClicks++;currentTitle="Next song "+nextClicks; });
      if (selector.includes("previous-button")) return button(() => { previousClicks++;currentTitle="Previous song "+previousClicks; });
      if (selector.includes(".title")) return {textContent: currentTitle};
      if (selector.includes(".byline")) return {textContent: "Artist"};
      return null;
    }
  };
  vm.runInNewContext(pageControlsSource+"\n"+await fs.readFile(new URL("./probe.js", import.meta.url), "utf8"), {
    window, document, navigator: {}, URL, Date, performance,
    location: {href: "https://music.youtube.com/watch?v=track-a", origin: "https://music.youtube.com"},
    HTMLMediaElement: {HAVE_FUTURE_DATA: 3}, setInterval() {}
  });
  async function command(id, action, value, overrides = {}) {
    const command = {id, action, mediaId: "track-a", createdAt: Date.now() / 1000, ...overrides};
    if (value !== undefined) command.value = value;
    listeners.get("message")({source: window, origin: "https://music.youtube.com", data: {channel: "verciclone-command-v1", command}});
    await new Promise(resolve => setImmediate(resolve));
    return messages.filter(message => message.commandResult?.id === id).at(-1).commandResult;
  }
  assert.equal((await command("seek-1", "seekOffset", 10)).ok, true);
  assert.equal(video.currentTime, 40);
  assert.equal((await command("seek-1", "seekOffset", 10)).ok, true);
  assert.equal(video.currentTime, 40);
  await command("seek-2", "seekTo", 999);
  assert.equal(video.currentTime, 200);
  await command("pause", "playPause");
  assert.equal(video.paused, true);
  await command("play", "playPause");
  assert.equal(video.paused, false);
  await command("next", "next");
  await command("previous", "previous");
  assert.equal(nextClicks, 1);
  assert.equal(previousClicks, 1);
  assert.equal((await command("expired", "seekTo", 5, {createdAt: Date.now() / 1000 - 10})).ok, false);
  assert.equal((await command("wrong-track", "seekTo", 5, {mediaId: "other"})).ok, false);
  assert.equal(video.currentTime, 200);
});

test("worker sends native commands only to the selected document and relays page acknowledgments", async () => {
  const previousChrome = globalThis.chrome;
  const previousInterval = globalThis.setInterval;
  const handlers = {};
  const sent = [];
  const deliveries = [];
  const port = {
    onMessage: {addListener: callback => { handlers.native = callback; }},
    onDisconnect: {addListener() {}}, postMessage: message => sent.push(message)
  };
  globalThis.chrome = {
    runtime: {id: "test", connectNative: () => port, onMessage: {addListener: callback => { handlers.page = callback; }}},
    action: {setBadgeText() {}, setBadgeBackgroundColor() {}},
    tabs: {onRemoved: {addListener() {}}, onUpdated: {addListener() {}},
      sendMessage: async (tabId, message, options) => {
        deliveries.push({tabId, message, options});
        return {id: message.command.id, ok: true};
      }}
  };
  globalThis.setInterval = () => {};
  try {
    await import(`./worker.mjs?controls=${Date.now()}`);
    handlers.page({type: "playback", snapshot: {title: "Song", artist: "Artist", paused: false, pageURL: "https://music.youtube.com/watch?v=a", sequence: 1, documentID: "probe-doc"}},
      {id: "test", tab: {id: 8}, frameId: 0, documentId: "chrome-doc", url: "https://music.youtube.com/watch?v=a"});
    const command = {id: "control-1", createdAt: Date.now() / 1000, tabId: 8, documentID: "chrome-doc", mediaId: "a", action: "playPause"};
    handlers.native({ok: true, command: {...command, tabId: 9}});
    assert.equal(deliveries.length, 0);
    handlers.native({ok: true, command});
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(deliveries.length, 1);
    assert.equal(deliveries[0].tabId, 8);
    assert.equal(deliveries[0].options.documentId, "chrome-doc");
    assert.equal(sent.at(-1).type, "commandResult");
    assert.equal(sent.at(-1).delivered, true);
    handlers.native({ok: true, command});
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(deliveries.length, 1);
  } finally {
    globalThis.chrome = previousChrome;
    globalThis.setInterval = previousInterval;
  }
});

async function observationHarness() {
  const messages = [], observers = [], timeouts = [];
  let monotonic = 0, interval, advertisement = false;
  const video = {currentTime: 1, duration: 200, paused: false, playbackRate: 1, readyState: 4,
    addEventListener() {}, removeEventListener() {}};
  const bar = {};
  const player = {classList: {contains: name => advertisement && name === "ad-showing"}, getVideoData: () => ({video_id: "a"})};
  const window = {postMessage: value => messages.push(value), addEventListener() {}};
  const document = {addEventListener() {}, querySelector: selector => {
    if (selector === "ytmusic-player video") return video;
    if (selector === "ytmusic-player-bar") return bar;
    if (selector === "#movie_player") return player;
    if (selector.includes(".title")) return {textContent: "Song"};
    if (selector.includes(".byline")) return {textContent: "Artist"};
    return null;
  }};
  class Observer {
    constructor(callback) { this.callback = callback; observers.push(this); }
    observe(target) { this.target = target; }
    disconnect() {}
  }
  vm.runInNewContext(pageControlsSource+"\n"+await fs.readFile(new URL("./probe.js", import.meta.url), "utf8"), {
    window, document, navigator: {}, URL, Date, performance: {now: () => monotonic}, MutationObserver: Observer,
    location: {href: "https://music.youtube.com/watch?v=a", origin: "https://music.youtube.com"},
    HTMLMediaElement: {HAVE_FUTURE_DATA: 3}, setInterval: callback => { interval = callback; },
    setTimeout: (callback, delay) => { timeouts.push({callback, delay}); }
  });
  return {messages, video, bar, player, observers, timeouts,
    step: (ms, position = video.currentTime) => { monotonic = ms; video.currentTime = position; interval(); },
    setAdvertisement: value => { advertisement = value; },
    latest: () => messages.at(-1).snapshot};
}

test("frozen currentTime buffers even without waiting events and resumes when media advances", async () => {
  const h = await observationHarness();
  assert.equal(h.latest().buffering, false);
  h.step(200);
  assert.equal(h.latest().buffering, false);
  h.step(500);
  assert.equal(h.latest().buffering, true);
  const stalledRevision = h.latest().clockRevision;
  h.step(1000, 1.5);
  assert.equal(h.latest().buffering, false);
  assert.ok(h.latest().clockRevision > stalledRevision);
  h.video.paused = true;
  h.step(1500);
  assert.equal(h.latest().buffering, false);
});

test("metadata/ad mutations emit coalesced samples while time text and unrelated classes are ignored", async () => {
  const h = await observationHarness();
  const barObserver = h.observers.find(observer => observer.target === h.bar);
  const playerObserver = h.observers.find(observer => observer.target === h.player);
  const irrelevant = {matches: () => false, closest: () => null, querySelector: () => null};
  barObserver.callback([{target: irrelevant, addedNodes: [], removedNodes: []}]);
  playerObserver.callback([]);
  assert.equal(h.timeouts.length, 0);
  const title = {matches: () => true};
  barObserver.callback([{target: title, addedNodes: [], removedNodes: []}]);
  barObserver.callback([{target: title, addedNodes: [], removedNodes: []}]);
  assert.equal(h.timeouts.length, 1);
  assert.equal(h.timeouts[0].delay, 16);
  h.timeouts.shift().callback();
  assert.equal(h.latest().event, "metadata");
  h.setAdvertisement(true);
  playerObserver.callback([]);
  playerObserver.callback([]);
  assert.equal(h.timeouts.length, 1);
  assert.equal(h.timeouts[0].delay, 100);
  h.timeouts.shift().callback();
  assert.equal(h.latest().isAdvertisement, true);
});


test("pending confirmed Next is invoked once across duplicate page commands and missing confirmation is never retried",async()=>{
 const messages=[],listeners=new Map(),observers=[],timers=new Map();let title="Song",clicks=0,timerID=0;
 const video={currentTime:30,duration:200,playbackRate:1,paused:false,ended:false,readyState:4,addEventListener(){},removeEventListener(){}};
 const button={disabled:false,getAttribute:()=>null,click:()=>{clicks++;}};
 const bar={querySelector:selector=>selector.includes("next-button")?button:null};
 const player={classList:{contains:()=>false},getVideoData:()=>({video_id:"track-a"})};
 const window={postMessage:message=>messages.push(message),addEventListener:(name,callback)=>listeners.set(name,callback)};
 const document={addEventListener(){},removeEventListener(){},querySelector:selector=>selector==="ytmusic-player video"?video:selector==="ytmusic-player-bar"?bar:selector==="#movie_player"?player:selector.includes(".title")?{textContent:title}:selector.includes(".byline")?{textContent:"Artist"}:null};
 const context=vm.createContext({window,document,navigator:{},location:{origin:"https://music.youtube.com",href:"https://music.youtube.com/watch?v=track-a"},URL,Date,performance,HTMLMediaElement:{HAVE_FUTURE_DATA:3},setInterval(){},setTimeout(fn,delay){timers.set(++timerID,{fn,delay});return timerID;},clearTimeout:id=>timers.delete(id),MutationObserver:class{constructor(callback){this.callback=callback;this.active=true;observers.push(this);}observe(){}disconnect(){this.active=false;}}});
 vm.runInContext(pageControlsSource+"\n"+await fs.readFile(new URL("./probe.js",import.meta.url),"utf8"),context);
 const send=id=>listeners.get("message")({source:window,origin:"https://music.youtube.com",data:{channel:"verciclone-command-v1",command:{id,action:"next",mediaId:"track-a",createdAt:Date.now()/1000}}});
 send("pending");send("pending");assert.equal(clicks,1);assert.equal(messages.filter(m=>m.commandResult?.id==="pending").length,0);
 title="New song";for(const observer of observers)if(observer.active)observer.callback([]);await new Promise(resolve=>setImmediate(resolve));
 assert.equal(messages.filter(m=>m.commandResult?.id==="pending").length,2);assert.ok(messages.filter(m=>m.commandResult?.id==="pending").every(m=>m.commandResult.ok));assert.equal(timers.size,0);
 send("pending");await new Promise(resolve=>setImmediate(resolve));assert.equal(clicks,1,"same UUID after acknowledgment reuses its result");
 send("unconfirmed");assert.equal(clicks,2);for(const timer of [...timers.values()])if(timer.delay===1100)timer.fn();await new Promise(resolve=>setImmediate(resolve));
 const result=messages.find(m=>m.commandResult?.id==="unconfirmed").commandResult;assert.equal(result.ok,false);assert.match(result.error,/did not confirm.*not repeated/);
 send("unconfirmed");await new Promise(resolve=>setImmediate(resolve));assert.equal(clicks,2,"a missed acknowledgment never issues another skip");
});

test("content transport coalesces duplicate pending command delivery and replies to all callers once",async()=>{
 const listeners=new Map(),timers=new Map(),posted=[],replies=[];let receiver,timerID=0;
 const window={postMessage:value=>posted.push(value),addEventListener:(name,callback)=>listeners.set(name,callback)};
 const chrome={runtime:{id:"extension",sendMessage:async()=>({}),onMessage:{addListener:callback=>receiver=callback}}};
 vm.runInNewContext(await fs.readFile(new URL("./content.js",import.meta.url),"utf8"),{window,chrome,location:{origin:"https://music.youtube.com"},setTimeout(fn){timers.set(++timerID,fn);return timerID;},clearTimeout:id=>timers.delete(id)});
 const message={type:"command",command:{id:"same",action:"next"}};
 assert.equal(receiver(message,{id:"extension"},value=>replies.push(value)),true);assert.equal(receiver(message,{id:"extension"},value=>replies.push(value)),true);
 assert.equal(posted.length,1);assert.equal(timers.size,1);
 listeners.get("message")({source:window,origin:"https://music.youtube.com",data:{channel:"verciclone-playback-v1",commandResult:{id:"same",ok:true}}});
 assert.equal(replies.length,2);assert.ok(replies.every(r=>r.ok));assert.equal(timers.size,0);
 receiver(message,{id:"foreign"},value=>replies.push(value));assert.equal(posted.length,1);
});
