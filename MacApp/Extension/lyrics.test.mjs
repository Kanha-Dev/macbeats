import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs/promises";
import vm from "node:vm";
import "./lyrics-protocol.js";

const protocol = globalThis.MacBeatsLyricsProtocol;
function publication(now = Date.now() / 1000, extra = {}) {
  return {protocolVersion: 1, revision: "timeline-one", mode: "macBeats", mediaId: "track-a",
    title: "Track", artist: "Artist", status: "ready", message: "Ready", source: "Test provider",
    timing: "word", timingOffset: .2, style: "Constellation", createdAt: now, expiresAt: now + 8,
    lines: [{text: "Safe <img> words", start: 2, end: 4, words: [
      {text: "Safe", start: 2, end: 2.5}, {text: "<img>", start: 2.7, end: 3}, {text: "words", start: 3, end: 4}]}], ...extra};
}

test("browser timelines reject expiry, malformed timing, excessive payload, and unknown modes", () => {
  const value = publication(100);
  assert.equal(protocol.validatePublication(value, 100), value);
  for (const change of [{expiresAt: 100}, {createdAt: 102}, {createdAt: 100.5, expiresAt: 100.25}, {expiresAt: 120}, {mode: "other"},
    {timingOffset: NaN}, {mediaId: 123}, {lines: Array(1501).fill(value.lines[0])},
    {lines: [{...value.lines[0], start: -1}]}, {lines: [{...value.lines[0], words: [{text: "x", start: 3, end: 2}]}]}]) {
    assert.equal(protocol.validatePublication({...value, ...change}, 100), null, JSON.stringify(change).slice(0, 90));
  }
  assert.equal(protocol.matchesTrack(value, {mediaId: "track-a", connected: true}, 100), true);
  assert.equal(protocol.matchesTrack(value, {mediaId: "other", connected: true}, 100), false);
  assert.equal(protocol.matchesTrack(value, {mediaId: "track-a", connected: true, isAdvertisement: true}, 100), false);
  assert.equal(protocol.matchesTrack(value, {mediaId: "track-a", connected: true}, 109), false);
});

test("browser timing preserves gaps, applies seek selection, and accepts exact boundaries", () => {
  const words = publication(100).lines[0].words;
  assert.equal(protocol.activeIndex(words, 1), -1);
  assert.equal(protocol.activeIndex(words, 2), 0);
  assert.equal(protocol.activeIndex(words, 2.6), -1);
  assert.equal(protocol.activeIndex(words, 3), 2);
  assert.equal(protocol.activeIndex(words, 4.1), -1);
  assert.equal(protocol.activeIndex(words, 2.1), 0);
});

test("mixed timing requires honest per-word flags and exact source/estimate counts", () => {
  const value=publication(100,{timing:"mixed",sourceWordCount:2,estimatedWordCount:1});
  value.lines[0].words=value.lines[0].words.map((word,index)=>({...word,timing:index===1?"estimated":"sourceWord"}));
  assert.equal(protocol.validatePublication(value,100),value);
  for(const change of [{sourceWordCount:3},{estimatedWordCount:0},{sourceWordCount:undefined},{estimatedWordCount:-1}])
    assert.equal(protocol.validatePublication({...value,...change},100),null);
  const missing=structuredClone(value);delete missing.lines[0].words[0].timing;
  assert.equal(protocol.validatePublication(missing,100),null);
  assert.equal(protocol.validatePublication({...value,timing:"word"},100),null);
  assert.equal(protocol.validatePublication({...value,timing:"estimated"},100),null);
});

// A deliberately small DOM fixture checks ownership/restoration and safe text
// construction. Actual YouTube layout/paint is checked in live Chrome separately.
async function panelHarness({textBox,projectedBox,reducedMotion=true,computedStyle} = {}) {
  let now = 100, target = null, interval, rafID = 0, statusPublication = null;
  const frames = new Map(), requests = [];
  const resizers = [], documentListeners = new Map(), motionListeners = new Map();
  const mediaQuery={matches:reducedMotion,addEventListener:(name,callback)=>motionListeners.set(name,callback)};
  let textBoxReads = 0, projectionReads = 0;
  class Node {
    constructor(tag = "div") {
      if(!projectedBox)this.cloneNode=undefined;
      this.tagName = tag; this.children = []; this.attributes = new Map(); this.listeners = new Map();
      this.dataset = {}; this.style = {setProperty(name, value) {this[name] = value;}}; this.nodeType = 1; this._text = "";
      this.offsetTop = 20; this.clientHeight = 400; this.clientWidth = 600;
      const classes = new Set();
      Object.defineProperty(this,"className",{get:()=>[...classes].join(" "),set:value=>{classes.clear();String(value).split(/\s+/).filter(Boolean).forEach(name=>classes.add(name));}});
      this.classList = {contains: name => classes.has(name), add: name => classes.add(name), remove: name => classes.delete(name),
        toggle(name, force) { const enabled = force ?? !classes.has(name); if (enabled) classes.add(name); else classes.delete(name); return enabled; }};
    }
    append(...nodes) { for (const node of nodes) { if (node.fragment) this.append(...node.children); else { node.remove(); node.parentNode = this; this.children.push(node); } } }
    prepend(node) { node.parentNode = this; this.children.unshift(node); }
    replaceChildren(...nodes) { for (const node of this.children) node.parentNode = null; this.children = []; this.append(...nodes); }
    remove() { if (this.parentNode) this.parentNode.children = this.parentNode.children.filter(node => node !== this); this.parentNode = null; }
    cloneNode() {const copy=new Node(this.tagName);copy.className=this.className;copy.textContent=this.textContent;copy.style={...this.style};copy.attributes=new Map(this.attributes);return copy;}
    attachShadow() { this.shadowRoot = new Node("shadow"); this.shadowRoot.parentNode = this; return this.shadowRoot; }
    setAttribute(name, value) { this.attributes.set(name, value); }
    getAttribute(name) { return this.attributes.get(name) ?? null; }
    removeAttribute(name) { this.attributes.delete(name); }
    toggleAttribute(name, value) { if (value) this.setAttribute(name, ""); else this.removeAttribute(name); }
    addEventListener(name, callback) { this.listeners.set(name, callback); }
    matches() { return this.getAttribute("page-type") === "MUSIC_PAGE_TYPE_TRACK_LYRICS"; }
    scrollTo() {} focus() {}
    get parentElement() { return this.parentNode; }
    get offsetWidth() { if(!this.classList.contains("scene-word")||!textBox)return undefined;textBoxReads++;return textBox(this).width; }
    get offsetHeight() { if(!this.classList.contains("scene-word")||!textBox)return undefined;textBoxReads++;return textBox(this).height; }
    getBoundingClientRect() {if(this.getAttribute("data-mac-beats-geometry-probe")!==null&&projectedBox){projectionReads++;return projectedBox(this);}return {top:0,bottom:this.clientHeight,left:0,right:this.clientWidth,width:this.clientWidth,height:this.clientHeight}; }
    getClientRects() { return this.isConnected ? [this.getBoundingClientRect()] : []; }
    get isConnected() { return this === root || !!this.parentNode?.isConnected; }
    set textContent(value) { this._text = value; this.children = []; }
    get textContent() { return this._text + this.children.map(node => node.textContent).join(""); }
  }
  const root = new Node("document"), head = new Node("head"); root.append(head);
  const video = {currentTime: 2.9, paused: false};
  function find(node, predicate) { if (predicate(node)) return node; if(node.shadowRoot){const result=find(node.shadowRoot,predicate);if(result)return result;} for (const child of node.children) { const result = find(child, predicate); if (result) return result; } return null; }
  const document = {head, documentElement: root, visibilityState: "visible", addEventListener: (name,callback) => documentListeners.set(name,callback),
    createElement: tag => new Node(tag), createTextNode: text => { const node = new Node("#text"); node.nodeType = 3; node.textContent = text; return node; },
    createDocumentFragment: () => { const node = new Node(); node.fragment = true; return node; },
    getElementById: id => find(root, node => node.id === id),
    querySelector: selector => selector.includes("MUSIC_PAGE_TYPE_TRACK_LYRICS") ? (target?.matches() ? target : null)
      : selector === "ytmusic-player video" ? video : null};
  const context = vm.createContext({document, Date: {now: () => now * 1000}, performance: {now: () => now * 1000},
    ...(computedStyle?{getComputedStyle:computedStyle}:{}),
    matchMedia: () => mediaQuery, MutationObserver: class { observe() {} },
    ResizeObserver: class { constructor(callback) {this.callback=callback;this.nodes=new Set();this.disconnected=false;resizers.push(this);} observe(node) {this.nodes.add(node);} disconnect() {this.nodes.clear();this.disconnected=true;} },
    setTimeout() {}, setInterval: callback => { interval = callback; },
    requestAnimationFrame: callback => { frames.set(++rafID, callback); return rafID; }, cancelAnimationFrame: id => frames.delete(id),
    chrome: {runtime: {sendMessage: async message => {
      requests.push(message); return {ok: true, ...(message.type === "lyricsStatus" ? {publication: statusPublication} : {})};
    }}}});
  for (const file of ["lyrics-protocol.js", "lyrics-panel.js"]) vm.runInContext(await fs.readFile(new URL(file, import.meta.url), "utf8"), context);
  return {context, requests, video, get textBoxReads() {return textBoxReads;}, get projectionReads() {return projectionReads;}, get frameCount() { return frames.size; },
    resizers,
    motion(value) {mediaQuery.matches=value;motionListeners.get("change")?.();},
    visible(value) {document.visibilityState=value?"visible":"hidden";documentListeners.get("visibilitychange")?.();},
    resize(width,height) {root.clientWidth=width;root.clientHeight=height;if(target){target.clientWidth=width;target.clientHeight=height;}
      const stage=target&&find(target,node=>node.className==="stage");if(stage){stage.clientWidth=Math.max(1,width-28);stage.clientHeight=Math.max(1,height-100);}
      resizers.filter(observer=>!observer.disconnected).forEach(observer=>observer.callback([]));},
    status(value) { statusPublication = value; },
    target(type) { if (!target) { target = new Node("ytmusic-tab-renderer"); root.append(target); target.append(new Node("native-lyrics")); }
      target.setAttribute("page-type", type); interval(); return target; },
    advance(time) { now = time; interval(); },
    tick() { const batch = [...frames.values()]; frames.clear(); batch.forEach(callback => callback()); },
    find, root, get targetNode() { return target; }};
}

test("lyrics panel labels estimated sync and preserves mixed source/estimate counts",async()=>{
  const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),panel=h.context.macBeatsLyricsPanel;
  const value=publication(100,{timing:"mixed",sourceWordCount:2,estimatedWordCount:1});
  value.lines[0].words=value.lines[0].words.map((word,index)=>({...word,timing:index===1?"estimated":"sourceWord"}));
  panel.updatePlayback({connected:true,mediaId:"track-a"});panel.updatePublication(value);
  const host=target.children[0];
  assert.equal(h.find(host,node=>node.className==="badge").textContent,"Estimated word by word sync");
  assert.ok(h.find(host,node=>node.className==="source-label").textContent.includes("2 source-timed / 1 estimated"));
});

test("lyrics panel only mounts in Lyrics, preserves native nodes, renders literal text, and restores on mismatch/expiry", async () => {
  const h = await panelHarness();
  const target = h.target("MUSIC_PAGE_TYPE_TRACK_RELATED");
  assert.equal(target.children.length, 1);
  h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS");
  const native = target.children[1], host = target.children[0];
  assert.equal(host.id, "mac-beats-lyrics-root");
  const panel = h.context.macBeatsLyricsPanel;
  panel.updatePlayback({connected: true, mediaId: "track-a"});
  panel.updatePublication(publication(100));
  assert.equal(target.getAttribute("data-mac-beats-mode"), "macBeats");
  assert.equal(target.children[1], native);
  assert.ok(host.shadowRoot.textContent.includes("Safe <img> words"));
  assert.equal(h.find(host.shadowRoot, node => node.tagName === "img"), null);
  h.tick();
  assert.ok(h.find(host.shadowRoot, node => node.classList.contains("line")).classList.contains("active"));
  const defaultButton = h.find(host.shadowRoot, node => node.dataset.mode === "default");
  await defaultButton.listeners.get("click")();
  await Promise.resolve();
  assert.equal(target.getAttribute("data-mac-beats-mode"), null);
  assert.ok(h.requests.some(message => message.type === "lyricsPreference" && message.mode === "default"));
  panel.updatePublication(publication(100, {revision: "two", mode: "default"}));
  panel.updatePublication(publication(100, {revision: "three", mode: "macBeats"}));
  assert.equal(target.getAttribute("data-mac-beats-mode"), "macBeats");
  panel.updatePlayback({connected: true, mediaId: "different-track"});
  assert.equal(target.getAttribute("data-mac-beats-mode"), null);
  panel.updatePlayback({connected: true, mediaId: "track-a"});
  h.advance(109);
  assert.equal(target.getAttribute("data-mac-beats-mode"), null);
  h.target("MUSIC_PAGE_TYPE_TRACK_RELATED");
  assert.deepEqual(target.children, [native]);
});

test("native mode updates apply both ways without echoing a preference, and periodic status repairs a lost push", async () => {
  const h = await panelHarness();
  const target = h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"), host = target.children[0];
  const panel = h.context.macBeatsLyricsPanel;
  panel.updatePlayback({connected: true, mediaId: "track-a"});
  panel.updatePublication(publication(100));
  const selected = value => h.find(host.shadowRoot, node => node.dataset.mode === value).getAttribute("aria-checked");
  assert.equal(selected("macBeats"), "true");
  panel.updatePublication(publication(100.1, {mode: "default", revision: "native-default"}));
  assert.equal(selected("default"), "true");
  assert.equal(target.getAttribute("data-mac-beats-mode"), null);
  panel.updatePublication(publication(100.2, {revision: "native-mac-beats"}));
  assert.equal(selected("macBeats"), "true");
  // Model a changed app setting whose worker->tab push was dropped. The panel
  // must recover through its own request channel, including while Default.
  h.status(publication(101, {mode: "default", revision: "lost-push"}));
  h.advance(102);
  await Promise.resolve(); await Promise.resolve();
  assert.equal(selected("default"), "true");
  assert.equal(target.getAttribute("data-mac-beats-mode"), null);
  h.status(publication(103, {mode: "macBeats", revision: "lost-return-push"}));
  h.advance(104);
  await Promise.resolve(); await Promise.resolve();
  assert.equal(selected("macBeats"), "true");
  assert.equal(target.getAttribute("data-mac-beats-mode"), "macBeats");
  panel.updatePublication(publication(100, {mode: "default", revision: "out-of-order"}));
  assert.equal(selected("macBeats"), "true");
  assert.equal(h.requests.filter(message => message.type === "lyricsPreference").length, 0);
});

test("worker routes lyrics to known documents and rejects foreign mode requests", async () => {
  const previousChrome = globalThis.chrome, previousInterval = globalThis.setInterval;
  const handlers = {}, sent = [], deliveries = [];
  const port = {onMessage: {addListener: callback => { handlers.native = callback; }}, onDisconnect: {addListener() {}}, postMessage: value => sent.push(value)};
  globalThis.chrome = {runtime: {id: "test", connectNative: () => port, onMessage: {addListener: callback => { handlers.page = callback; }}},
    action: {setBadgeText() {}, setBadgeBackgroundColor() {}},
    tabs: {onRemoved: {addListener() {}}, onUpdated: {addListener() {}}, sendMessage: async (...args) => { deliveries.push(args); return {ok: true}; }}};
  globalThis.setInterval = () => {};
  try {
    await import(`./worker.mjs?lyrics=${Date.now()}`);
    const sender = {id: "test", frameId: 0, tab: {id: 1}, documentId: "doc-one", url: "https://music.youtube.com/watch?v=track-a"};
    handlers.page({type: "playback", snapshot: {title: "Track", artist: "Artist", mediaId: "track-a", paused: false, sequence: 1, pageURL: sender.url}}, sender);
    handlers.native({ok: true, lyricsPublication: publication()});
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(deliveries.length, 1);
    assert.equal(deliveries[0][2].documentId, "doc-one");
    assert.equal(deliveries[0][1].type, "lyricsPublication");
    let statusReply;
    assert.equal(handlers.page({type: "lyricsStatus"}, sender, value => { statusReply = value; }), true);
    assert.equal(sent.at(-1).type, "lyricsStatus");
    const fromNative = publication(Date.now() / 1000, {mode: "default", revision: "from-native"});
    handlers.native({ok: true, lyricsPublication: fromNative});
    assert.equal(statusReply.publication.mode, "default");
    assert.equal(statusReply.publication.revision, "from-native");
    const before = sent.length;
    handlers.page({type: "lyricsPreference", mode: "default"}, {...sender, url: "https://attacker.example"}, () => {});
    handlers.page({type: "lyricsPreference", mode: "other"}, sender, () => {});
    handlers.page({type: "lyricsPreference", mode: "macBeats", textMode: "english-translation"}, sender, () => {});
    assert.equal(sent.length, before);
    let reply;
    handlers.page({type: "lyricsPreference", mode: "default"}, sender, value => { reply = value; });
    assert.equal(reply.ok, true);
    assert.equal(sent.at(-1).type, "lyricsPreference");
    assert.equal(sent.at(-1).mode, "default");
    assert.equal(sent.at(-1).tabId, 1);
    handlers.page({type:"lyricsPreference",mode:"macBeats",style:"Cutout"},sender,()=>{});
    assert.equal(sent.at(-1).style,"Sunflower","legacy browser preference migrates before native transport");
    handlers.page({type:"lyricsPreference",mode:"macBeats",textMode:"romanized"},sender,()=>{});
    assert.equal(sent.at(-1).textMode,"romanized");
    assert.equal(sent.at(-1).mediaId,"track-a","writing changes remain bound to the selected document/recording");
  } finally { globalThis.chrome = previousChrome; globalThis.setInterval = previousInterval; }
});

test("lyric writing button requests supplied-first Romanized mode and labels local fallback without mode echoes", async () => {
  const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),panel=h.context.macBeatsLyricsPanel;
  panel.updatePlayback({connected:true,mediaId:"track-a"});
  panel.updatePublication(publication(100,{mode:"default",textMode:"original",readingOrigin:"original"}));
  const host=target.children[0],toggle=h.find(host.shadowRoot,n=>n.className==="reading-toggle");
  assert.equal(toggle.textContent,"Original ⇄");
  assert.ok(toggle.title.includes("Supplied lyrics first"));
  toggle.listeners.get("click")(); await new Promise(resolve=>setImmediate(resolve));
  assert.ok(h.requests.some(message=>message.type==="lyricsPreference"&&message.mode==="macBeats"&&message.textMode==="romanized"));
  assert.equal(toggle.getAttribute("aria-pressed"),"true");
  panel.updatePublication(publication(100,{revision:"local-reading",textMode:"romanized",readingOrigin:"local",readingStatus:"Locally converted; pronunciation can vary."}));
  const origin=h.find(host.shadowRoot,n=>n.className==="reading-origin");
  assert.equal(origin.hidden,false); assert.equal(origin.textContent,"Locally converted");
  assert.ok(origin.title.includes("pronunciation can vary"));
  const count=h.requests.filter(message=>message.type==="lyricsPreference").length;
  panel.updatePublication(publication(100,{revision:"supplied-reading",textMode:"romanized",readingOrigin:"source",readingStatus:"Supplied reading"}));
  assert.equal(origin.textContent,"Supplied reading");
  assert.equal(h.requests.filter(message=>message.type==="lyricsPreference").length,count,"native writing updates do not echo preferences");
  panel.updatePublication(publication(100,{revision:"reading-search",textMode:"romanized",readingOrigin:"original",readingStatus:"Searching for Latin-letter lyrics…"}));
  assert.equal(origin.textContent,"Finding a Latin reading…");
  panel.updatePublication(publication(100,{revision:"reading-unavailable",textMode:"romanized",readingOrigin:"original",readingStatus:"A reliable Latin reading is unavailable; original text kept."}));
  assert.equal(origin.textContent,"Original text","an unsupported script must not be left in an endless searching state");
  toggle.listeners.get("click")(); await new Promise(resolve=>setImmediate(resolve));
  assert.equal(h.requests.at(-1).textMode,"original");
  panel.updatePublication(publication(100,{revision:"original-reading",textMode:"original",readingOrigin:"original"}));
  assert.equal(toggle.textContent,"Original ⇄"); assert.equal(origin.hidden,true);
  for(const change of [{textMode:"translation"},{textMode:null},{readingOrigin:"guessed"},{readingStatus:"x".repeat(513)}])
    assert.equal(protocol.validatePublication(publication(100,change),100),null);
});


test("all17styles render bounded native-tab scenes and Simple remains the readable line view", async () => {
  const h = await panelHarness();
  const target = h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"), host = target.children[0], native = target.children[1];
  const panel = h.context.macBeatsLyricsPanel;
  panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});
  for (const [index,style] of protocol.styles.entries()) {
    panel.updatePublication(publication(100,{style,revision:"style-"+index,palette:["#eeeeee","#f8f2d0","#777777"]}));
    h.tick();
    assert.equal(host.getAttribute("data-style"),style);
    const select=h.find(host.shadowRoot,node=>node.tagName==="select");
    assert.equal(select.children.length,17); assert.equal(select.value,style);
    const lines=h.find(host.shadowRoot,node=>node.className==="lines"), stage=h.find(host.shadowRoot,node=>node.className==="stage");
    assert.equal(lines.hidden,style!=="Simple"); assert.equal(stage.hidden,style==="Simple");
    if(style!=="Simple"){
      const words=stage.children.filter(node=>node.classList.contains("scene-word")&&!node.classList.contains("retired"));
      assert.ok(words.length>0 && words.length<=18,style);
      assert.ok(words.some(node=>node.classList.contains("current")),style);
      assert.equal(h.find(stage,node=>node.tagName==="img"),null);
    }
    assert.equal(target.children[1],native);
  }
  panel.updatePublication(publication(100,{style:"Simple",revision:"line-source",timing:"line"}));
  assert.ok(host.shadowRoot.textContent.includes("Line by line sync"));
  panel.updatePlayback({connected:true,mediaId:"track-a",isAdvertisement:true});
  assert.equal(target.getAttribute("data-mac-beats-mode"),null);
  assert.equal(h.frameCount,0,"no orphan animation clock during ads/unavailable timelines");
});

test("horizontal browser styles keep sentence geometry, context, and timing across cues and seeks", async t => {
  // This fixture checks emitted geometry and DOM identity. Font shaping, paint,
  // and the non-reduced-motion animation still require live Chrome inspection.
  const line = (text, start) => {
    const words = text.split(" ").map((text, index) => ({text, start:start + index * .5, end:start + (index + 1) * .5}));
    return {text, start, end:words.at(-1).end, words};
  };
  const position = node => {
    const match = /^translate\(calc\(-50% \+ ([-\d.]+)px\),calc\(-50% \+ ([-\d.]+)px\)\)/.exec(node.style.transform);
    assert.ok(match, "word has finite horizontal and vertical placement");
    const point = {x:Number(match[1]), y:Number(match[2])};
    assert.ok(Number.isFinite(point.x) && Number.isFinite(point.y));
    return point;
  };
  for (const style of ["Visual", "Divide Ink", "Sharks", "Michael Jackson"]) await t.test(style, async () => {
    const h = await panelHarness();
    const target = h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"), host = target.children[0];
    const panel = h.context.macBeatsLyricsPanel;
    const lines = [line("Before the sunrise", 0), line("We dance through the night", 2.5), line("Until the light returns", 5)];
    h.video.currentTime = 2.4;
    panel.updatePlayback({connected:true, mediaId:"track-a", paused:false});
    panel.updatePublication(publication(100, {style, revision:"horizontal-" + style, lines}));
    h.tick();
    const stage = h.find(host.shadowRoot, node => node.className === "stage");
    const live = () => stage.children.filter(node => node.classList.contains("scene-word") && !node.classList.contains("retired"));
    const sentence = () => live().filter(node => node.classList.contains("current-line"));
    const currentText = () => live().find(node => node.classList.contains("current"))?.textContent;
    const firstSentence = sentence();
    assert.deepEqual(firstSentence.map(node => node.textContent), lines[1].words.map(word => word.text));
    const points = firstSentence.map(position);
    assert.ok(points.every((point,index)=>!index||point.y>=points[index-1].y-.01),"wrapped sentence rows read from top to bottom");
    assert.ok(points.every((point, index) => !index || Math.abs(point.y-points[index-1].y)>.01 || point.x > points[index - 1].x), "each row reads from left to right");
    const context = live().filter(node => node.classList.contains("context-line"));
    assert.ok(context.some(node => position(node).y < Math.min(...points.map(point=>point.y))), "previous cue appears above");
    assert.ok(context.some(node => position(node).y > Math.max(...points.map(point=>point.y))), "next cue appears below");
    assert.ok(context.every(node => Number(node.style.opacity) < .6), "context remains muted");
    assert.equal(currentText(), "We", "timing offset selects the first current-line word");
    h.video.currentTime = 3.4; h.tick();
    assert.equal(currentText(), "through", "highlight follows the tab clock within the sentence");
    assert.deepEqual(sentence(), firstSentence, "word changes retain the same sentence nodes");
    h.video.currentTime = 5; h.tick();
    assert.equal(currentText(), "Until", "cue boundary advances the highlighted word");
    assert.deepEqual(sentence().map(node => node.textContent), lines[2].words.map(word => word.text));
    assert.ok(live().length <= 18, "cue transition keeps the live scene bounded");
    const longLine = line(Array.from({length:80}, (_, index) => "word" + index).join(" "), 0);
    h.video.currentTime = 16.95;
    panel.updatePublication(publication(100, {style, revision:"long-" + style, lines:[longLine]})); h.tick();
    assert.equal(currentText(), "word34", "seek into a long cue includes the timed word");
    assert.ok(live().length <= 18, "long cues cannot create an unbounded scene");
    const firstPage = sentence().map(node => node.textContent);
    h.video.currentTime = 26.95; h.tick();
    assert.equal(currentText(), "word54", "later seek updates the visible cue segment");
    assert.notDeepEqual(sentence().map(node => node.textContent), firstPage, "long cues paginate to follow playback");
    assert.ok(live().length <= 18, "pagination remains bounded");
  });
});

test("style picker roundtrips independently without native update echoes and rejects malformed palettes", async () => {
  const h=await panelHarness(); const target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0];
  const panel=h.context.macBeatsLyricsPanel; panel.updatePlayback({connected:true,mediaId:"track-a"});
  panel.updatePublication(publication(100,{style:"Simple"}));
  const select=h.find(host.shadowRoot,node=>node.tagName==="select");
  select.value="Divide Ink"; await select.listeners.get("change")(); await Promise.resolve();
  assert.ok(h.requests.some(message=>message.type==="lyricsPreference"&&message.mode==="macBeats"&&message.style==="Divide Ink"));
  const count=h.requests.filter(message=>message.type==="lyricsPreference").length;
  panel.updatePublication(publication(100,{style:"Divide Ink",revision:"ack"}));
  panel.updatePublication(publication(100,{style:"Spider-Verse",revision:"native-change"}));
  assert.equal(select.value,"Spider-Verse");
  assert.equal(h.requests.filter(message=>message.type==="lyricsPreference").length,count);
  for(const palette of [["url(evil)"],["#fff"],Array(4).fill("#ffffff"),[null]])assert.equal(protocol.validatePublication(publication(100,{palette}),100),null);
  assert.equal(protocol.style("unknown"),false); assert.equal(protocol.styles[0],"Simple");assert.equal(protocol.canonicalStyle("JJK"),"Visual");assert.equal(protocol.style("JJK"),false); assert.equal(protocol.styles.length,17);
});

test("legacy style names migrate at publication and preference validation edges", () => {
  for(const [oldName,newName] of [["Cutout","Sunflower"],["Neon Sign","Spider-Verse"],["Cinema","Sharks"],["Fisheye","Visual"],["Orbit","Constellation"],["Cascade","Ribbon"],["Ripple","Ribbon"],["Waveform","Michael Jackson"],["Stacked Type","Punk Rocker"],["After Hours","Naruto"]]){
    assert.equal(protocol.canonicalStyle(oldName),newName);
    assert.equal(protocol.validatePublication(publication(100,{style:oldName}),100).style,newName);
    assert.equal(protocol.style(oldName),false);
  }
  for(const invalid of ["constructor","toString","unknown",null,{},17]){
    assert.equal(protocol.canonicalStyle(invalid),null);
    assert.equal(protocol.validatePublication(publication(100,{style:invalid}),100),null);
  }
});

test("native untimed Japanese stays primary selectable text with attribution and no karaoke clock",async()=>{
  const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
  const original=["青い風と Tokyo の朝","","「明日へ」走ろう、君と！"];
  const lines=original.map(text=>({text,start:0,end:0,words:[]}));panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});
  for(const style of protocol.styles){
    panel.updatePublication(publication(100,{style,revision:"plain-"+style,timing:"untimed",source:"YouTube Music · Source: LyricFind",lines}));h.tick();
    const scroll=h.find(host.shadowRoot,node=>node.className==="lines"),stage=h.find(host.shadowRoot,node=>node.className==="stage");
    assert.equal(scroll.hidden,false);assert.equal(stage.hidden,true);assert.equal(h.frameCount,0);
    assert.equal(scroll.getAttribute("aria-label"),"Untimed Mac Beats lyrics");
    assert.deepEqual(scroll.children.map(node=>node.textContent),original);
    assert.ok(host.shadowRoot.textContent.includes("Only lyrics text"));assert.ok(host.shadowRoot.textContent.includes("Source: LyricFind"));
    assert.equal(target.getAttribute("data-mac-beats-mode"),"macBeats");
  }
  assert.equal(protocol.validatePublication(publication(100,{timing:"untimed",lines:[{text:"原文",start:1,end:2,words:[]}]}),100),null);
});

test("all17 visible recipes have five cumulative bounded iterations and CJK glyph fallback",async()=>{
  const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
  const words=["青い風","Tokyo","の朝","君と走ろう"].map((text,i)=>({text,start:i,end:i+1}));
  panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});h.video.currentTime=1.2;h.resize(260,300);
  const css=host.shadowRoot.textContent;assert.ok(css.includes("Hiragino Kaku Gothic ProN"));
  for(const style of protocol.styles)for(let designIteration=1;designIteration<=5;designIteration++){
    panel.updatePublication(publication(100,{style,designIteration,revision:`${style}-${designIteration}`,timingOffset:0,lines:[{text:"青い風 Tokyo の朝 君と走ろう",start:0,end:4,words}]}));h.tick();
    assert.equal(host.getAttribute("data-style"),style);assert.equal(host.getAttribute("data-iteration"),String(designIteration));
    if(style!=="Simple"){
      const stage=h.find(host.shadowRoot,node=>node.className==="stage");
      const current=stage.children.find(node=>node.classList.contains("scene-word")&&node.classList.contains("current")&&!node.classList.contains("retired"));
      assert.ok(current,`${style} v${designIteration} keeps source word`);assert.equal(current.textContent,"Tokyo");
      for(const node of stage.children.filter(node=>node.classList.contains("scene-word")&&!node.classList.contains("retired"))){const b=node.layoutBounds;assert.ok(b.x>=0&&b.y>=0&&b.x+b.width<=stage.clientWidth+.01&&b.y+b.height<=stage.clientHeight+.01);}
    }
  }
  for(const invalid of [0,6,1.5,"5"])assert.equal(protocol.validatePublication(publication(100,{designIteration:invalid}),100),null);
});

test("Punk paper letters preserve source spelling and readable word gaps through pagination",async()=>{
  const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
  panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});
  assert.ok(host.shadowRoot.textContent.includes('span:nth-child(3n+2){text-transform:lowercase}'),"v5 mixes displayed paper case without changing source nodes");
  let checkedGaps=0;
  for(const [width,height] of [[240,240],[760,760]])for(const text of [["Being","Kind","makes","night","brighter"],["青い風","Tokyo","の朝","君と","走ろう"]])for(let designIteration=1;designIteration<=5;designIteration++){
    const words=text.map((text,index)=>({text,start:index,end:index+1}));
    panel.updatePublication(publication(100,{style:"Punk Rocker",designIteration,revision:`punk-gap-${width}-${designIteration}-${text[0]}`,timingOffset:0,lines:[{text:text.join(" "),start:0,end:words.length,words}]}));
    h.resize(width,height);
    for(let active=0;active<words.length;active++){
      h.video.currentTime=active+.2;h.tick();
      const stage=h.find(host.shadowRoot,node=>node.className==="stage");
      const nodes=stage.children.filter(node=>node.classList.contains("scene-word")&&node.classList.contains("current-line")&&!node.classList.contains("retired"));
      const current=nodes.find(node=>node.classList.contains("current"));
      assert.ok(current,`v${designIteration} paginates to active word at ${width}px`);
      assert.equal(current.textContent,text[active]);assert.equal(current.getAttribute("aria-label"),text[active]);
      for(const left of nodes)for(const right of nodes){
        const a=left.layoutBounds,b=right.layoutBounds;
        if(Math.abs((a.y+a.height/2)-(b.y+b.height/2))>.01||a.x>=b.x)continue;
        const gap=b.x-a.x-a.width;
        assert.ok(gap>=parseFloat(left.style.fontSize)*.35,`${width}px v${designIteration} retains clear paper-to-paper word spacing: ${gap}`);
        checkedGaps++;
      }
    }
  }
  assert.ok(checkedGaps>20,"checks actual neighboring word bounds on both panel sizes");
});

test("native whole-line cues retain their last active presentation for two seconds without altering source timing",async()=>{
  const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
  const lines=[{text:"Original whole line",start:1,end:2,words:[{text:"Original whole line",start:1,end:2}]},
    {text:"Another original line",start:5,end:6,words:[{text:"Another original line",start:5,end:6}]}];
  const original=JSON.stringify(lines);panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});
  for(const style of protocol.styles.filter(name=>name!=="Simple")){
    h.video.currentTime=1.999;panel.updatePublication(publication(100,{style,timing:"line",timingOffset:0,revision:"gap-"+style,lines}));h.tick();
    const stage=h.find(host.shadowRoot,node=>node.className==="stage"),current=stage.children.find(node=>node.classList.contains("current")&&!node.classList.contains("retired"));
    assert.equal(current?.textContent,"Original whole line");
    for(const position of [2,3,3.999]){h.video.currentTime=position;h.tick();assert.equal(stage.children.find(node=>node.classList.contains("current")&&!node.classList.contains("retired")),current,style+" retains the exact word node");assert.equal(stage.style["--word-progress"],"1");assert.equal(host.getAttribute("data-source-active-word"),"-1");}
    h.video.currentTime=4;h.tick();assert.ok(!stage.children.some(node=>node.classList.contains("current")&&!node.classList.contains("retired")),style+" becomes symbols exactly two seconds after cue end");
    h.video.currentTime=5;h.tick();assert.equal(stage.children.find(node=>node.classList.contains("current")&&!node.classList.contains("retired"))?.textContent,"Another original line");
  }
  assert.equal(JSON.stringify(lines),original,"presentation must preserve complete native line text and timing");
});

test("actual panel resize bounds all17 scenes, paginates long cues, and releases resize/frame observers", async () => {
  const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
  const words=Array.from({length:80},(_,i)=>({text:i===34?"extremelylongoriginalwordthatmustwrapsafely":"word"+i,start:i*.5,end:(i+1)*.5}));
  const lines=[{text:words.map(word=>word.text).join(" "),start:0,end:40,words}];
  panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});h.video.currentTime=17;
  for(const [width,height] of [[240,240],[320,420],[760,760]])for(const [index,style] of protocol.styles.entries()){
    panel.updatePublication(publication(100,{style,revision:`bounds-${width}-${index}`,lines}));
    h.resize(width,height);h.tick();h.tick();
    assert.equal(host.style["--panel-height"],height+"px");
    if(style==="Simple")continue;
    const stage=h.find(host.shadowRoot,node=>node.className==="stage");
    const current=stage.children.find(node=>node.classList.contains("scene-word")&&node.classList.contains("current"));
    assert.ok(current,style+" keeps the timed word on narrow/short panels");
    for(const node of stage.children.filter(node=>node.classList.contains("scene-word")&&!node.classList.contains("retired"))){
      const bounds=node.layoutBounds;assert.ok(bounds,style);
      assert.ok(bounds.x>=-.01&&bounds.y>=-.01&&bounds.x+bounds.width<=stage.clientWidth+.01&&bounds.y+bounds.height<=stage.clientHeight+.01,style+" finite safe bounds");
    }
  }
  h.visible(false);assert.equal(h.frameCount,0,"hidden page stops animation");h.visible(true);assert.ok(h.frameCount>0);
  h.video.paused=true;h.tick();assert.equal(h.frameCount,0,"paused scene does not spin a frame clock");
  h.target("MUSIC_PAGE_TYPE_TRACK_RELATED");assert.equal(h.frameCount,0);assert.ok(h.resizers.every(observer=>observer.disconnected),"unmount disconnects resize observers");
  assert.ok(!host.shadowRoot.textContent.match(/\d(?:vh|vw)\b/),"scene type uses container geometry, not viewport font units");
});


test("browser scene surfaces stay transparent across every style and refinement",async()=>{
  const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0];
  const css=h.find(host.shadowRoot,node=>node.tagName==="style").textContent;
  // Inspect every scene-surface rule, including style and iteration overrides:
  // a later style must never reintroduce a rectangle over YouTube's canvas.
  let checked=0;
  for(const [,selectors,declarations] of css.matchAll(/([^{}]+)\{([^{}]*)\}/g)){
    if(!selectors.split(",").some(selector=>/(?:^:host$|(?:^|\s)\.(?:header|body|stage|lines)$)/.test(selector.trim())))continue;
    for(const [,property,value] of declarations.matchAll(/(?:^|;)\s*(background(?:-color|-image)?|backdrop-filter)\s*:\s*([^;]+)/g)){
      assert.ok(/^(?:transparent|none)(?:!important)?$/.test(value.trim()),`${selectors}: ${property} must reveal the parent canvas`);checked++;
    }
  }
  assert.ok(checked>=3,"covers the host, header, body, stage, and text scroller");
  assert.ok(css.includes('.current-line span{background:#e8d6a9'),"Punk retains its deliberate glyph paper");
  assert.ok(css.includes('mask-image:url('),"Divide Ink retains its local brush texture");
});

test("Visual packs a readable phrase across panel width and retains every active source word",async()=>{
  const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
  const text=["We","dance","through","the","night","together"],words=text.map((text,i)=>({text,start:i,end:i+1}));
  panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});
  panel.updatePublication(publication(100,{style:"Visual",timingOffset:0,lines:[{text:text.join(" "),start:0,end:6,words}]}));
  for(const [width,height] of [[240,240],[480,580],[760,760],[980,320]]){
    h.resize(width,height);
    for(let active=0;active<words.length;active++){
      h.video.currentTime=active+.2;h.tick();
      const stage=h.find(host.shadowRoot,node=>node.className==="stage");
      const visible=stage.children.filter(node=>node.classList.contains("scene-word")&&!node.classList.contains("retired")&&node.classList.contains("current-line"));
      assert.equal(visible.find(node=>node.classList.contains("current"))?.textContent,text[active]);
      const rows=new Map();
      for(const node of visible){const b=node.layoutBounds,key=(b.y+b.height/2).toFixed(2);rows.set(key,[...(rows.get(key)||[]),node]);}
      assert.ok([...rows.values()].some(row=>row.length>1),`${width}px composes words on a shared row`);
      assert.ok(visible.some(node=>node.layoutBounds.x+node.layoutBounds.width/2<stage.clientWidth*.45),`${width}px uses the left of its canvas`);
      assert.ok(visible.some(node=>node.layoutBounds.x+node.layoutBounds.width/2>stage.clientWidth*.55),`${width}px uses the right of its canvas`);
    }
  }
});

test("whole native line fitting consumes real browser wrapped height and caches geometry reads",async()=>{
  const h=await panelHarness({textBox:()=>({width:180,height:210})}),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
  const text="青い風と Tokyo の朝へ 君と走ろう and keep the complete native line";
  const line={text,start:0,end:8,words:[{text,start:0,end:8}]};
  panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});h.video.currentTime=2;
  panel.updatePublication(publication(100,{style:"Spider-Verse",timing:"line",timingOffset:0,lines:[line]}));h.resize(240,240);h.tick();
  const stage=h.find(host.shadowRoot,node=>node.className==="stage"),node=stage.children.find(node=>node.classList.contains("scene-word")&&!node.classList.contains("retired"));
  assert.equal(node.textContent,text);assert.equal(node.getAttribute("aria-label"),text);
  assert.ok(node.layoutBounds.height>stage.clientHeight*.8,`fits observed wrap: ${JSON.stringify(node.layoutBounds)} in ${stage.clientWidth}x${stage.clientHeight}, reads ${h.textBoxReads}`);
  assert.ok(node.layoutBounds.y>=0&&node.layoutBounds.y+node.layoutBounds.height<=stage.clientHeight);
  const reads=h.textBoxReads;h.video.currentTime=3;h.tick();assert.equal(h.textBoxReads,reads,"playback frames reuse unchanged shaped-text geometry");
  assert.deepEqual(line,{text,start:0,end:8,words:[{text,start:0,end:8}]},"layout never splits or retimes the original native cue");
});


test("Sunflower fits the browser projected 3D target without touching the visible transition",async()=>{
  const projectedBox=node=>{
    const match=/translate\(calc\(-50% \+ ([-\d.]+)px\),calc\(-50% \+ ([-\d.]+)px\)\) rotate\([^)]+\) scale\(([-\d.]+)\)/.exec(node.style.transform);
    assert.ok(match);assert.ok(node.style.transform.includes("perspective(850px) rotateY(-9deg) skewX(-4deg)"));
    assert.equal(node.style.visibility,"hidden");assert.equal(node.style.transition,"none");
    const [,x,y,scale]=match.map(Number),parent=node.parentNode;
    // Deliberately supply an observed asymmetric projection, larger and
    // shifted relative to offsetWidth/Height. The fitter must consume the
    // browser rectangle rather than repeating its 2D estimate.
    const width=1000*scale,height=260*scale,left=parent.clientWidth/2+x+90*scale-width/2,top=parent.clientHeight/2+y-55*scale-height/2;
    return{left,top,width,height,right:left+width,bottom:top+height};
  };
  const h=await panelHarness({textBox:()=>({width:820,height:140}),projectedBox}),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
  const text="We retain the complete native line while the projected paper tilts toward the light";
  panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});h.video.currentTime=2;
  panel.updatePublication(publication(100,{style:"Sunflower",timing:"line",timingOffset:0,lines:[{text,start:0,end:8,words:[{text,start:0,end:8}]}]}));h.resize(980,320);h.tick();
  const stage=h.find(host.shadowRoot,node=>node.className==="stage"),node=stage.children.find(node=>node.classList.contains("scene-word")&&!node.classList.contains("retired")),b=node.layoutBounds;
  assert.ok(h.projectionReads>1,"consumes projected target measurements");
  assert.ok(b.x>=stage.clientWidth*.06-.1&&b.y>=stage.clientHeight*.06-.1);
  assert.ok(b.x+b.width<=stage.clientWidth*.94+.1&&b.y+b.height<=stage.clientHeight*.94+.1,"actual projected target fits safe stage bounds");
  assert.equal(node.style.transition,undefined,"visible node retains its stylesheet transition");
  assert.ok(!stage.children.some(node=>node.getAttribute("data-mac-beats-geometry-probe")!==null),"measurement clone is removed");
  const reads=h.projectionReads;h.video.currentTime=3;h.tick();assert.equal(h.projectionReads,reads,"stable playback reuses projected target geometry");
});


test("four expressive art directions have ten separately validated, bounded refinements",async()=>{
  const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
  panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});
  const words=["Being","kind","青い風","Tokyo","makes","night","brighter"].map((text,i)=>({text,start:i,end:i+1}));
  for(const style of ["Punk Rocker","Blue Lock","Fullmetal Alchemist","Spider-Verse"])for(let pass=1;pass<=10;pass++)for(const [width,height] of [[240,240],[760,760],[980,320]]){
    h.resize(width,height);h.video.currentTime=2.3;
    panel.updatePublication(publication(100,{style,styleRefinement:pass,revision:`refined-${style}-${pass}-${width}`,timingOffset:0,lines:[{text:words.map(x=>x.text).join(" "),start:0,end:7,words}]}));h.tick();
    assert.equal(host.getAttribute("data-refinement"),String(pass));assert.equal(host.getAttribute("data-expressive")!==null,true);
    const art=h.find(host.shadowRoot,n=>n.className==="refinement-art");
    assert.equal(art.children.filter(n=>!n.hidden).length,[0,0,0,1,2,3,4,5,5,6][pass-1]);
    const stage=h.find(host.shadowRoot,n=>n.className==="stage"),nodes=stage.children.filter(n=>n.classList.contains("scene-word")&&!n.classList.contains("retired"));
    const current=nodes.find(n=>n.classList.contains("current"));assert.equal(current?.textContent,"青い風");assert.equal(current?.getAttribute("aria-label"),"青い風");
    for(const node of nodes){const b=node.layoutBounds;assert.ok(b.x>=0&&b.y>=0&&b.x+b.width<=stage.clientWidth+.01&&b.y+b.height<=stage.clientHeight+.01,`${style} pass${pass}: native tab bounds`);}
  }
  for(const bad of [0,11,1.5,"10",null])assert.equal(protocol.validatePublication(publication(100,{styleRefinement:bad}),100),null);
  for(let pass=1;pass<=10;pass++)assert.ok(protocol.validatePublication(publication(100,{styleRefinement:pass}),100));
});

test("Punk current paper explicitly owns foreground while retiring/context paper stays subdued",async()=>{
 const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
 panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});h.video.currentTime=2.2;panel.updatePublication(publication(100,{style:"Punk Rocker",timingOffset:0}));h.tick();
 const css=host.shadowRoot.textContent;assert.ok(css.includes(':host([data-style="Punk Rocker"]) .scene-word.current{z-index:10}'));assert.ok(css.includes(':host([data-style="Punk Rocker"]) .scene-word.retired{z-index:0!important}'));
 const stage=h.find(host.shadowRoot,n=>n.className==="stage"),current=stage.children.find(n=>n.classList.contains("current"));assert.equal(current.style.opacity,"1");
 for(const node of stage.children.filter(n=>n.classList.contains("scene-word")&&!n.classList.contains("current")&&!n.classList.contains("retired")))assert.ok(Number(node.style.opacity)<=.56);
});


test("exact requested style order and three bounded composition passes preserve source cues",async()=>{
 const expected=["Simple","Ship","Fisheye Visual","Visual","Constellation","Spotlight","Ribbon","Divide Ink","Sharks","Michael Jackson","Sunflower","Spider-Verse","Punk Rocker","Haikyuu","Blue Lock","Naruto","Fullmetal Alchemist"];assert.deepEqual(protocol.styles,expected);
 const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
 panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});
 const words=["青い風","we","Tokyo","dance","through","the","night"].map((text,i)=>({text,start:i,end:i+1}));
 const layouts=new Map();
 for(const style of ["Spotlight","Blue Lock","Spider-Verse","Haikyuu","Naruto","Fullmetal Alchemist"])for(let compositionIteration=1;compositionIteration<=3;compositionIteration++)for(const [width,height]of [[240,240],[760,760],[980,320]]){
  h.resize(width,height);h.video.currentTime=2.3;panel.updatePublication(publication(100,{style,compositionIteration,timingOffset:0,revision:`composition-${style}-${compositionIteration}-${width}`,lines:[{text:words.map(x=>x.text).join(" "),start:0,end:7,words}]}));h.tick();
  assert.equal(host.getAttribute("data-composition"),String(compositionIteration));
  const stage=h.find(host.shadowRoot,n=>n.className==="stage"),nodes=stage.children.filter(n=>n.classList.contains("scene-word")&&!n.classList.contains("retired")),current=nodes.find(n=>n.classList.contains("current"));assert.equal(current.textContent,"Tokyo");
  for(const n of nodes){const b=n.layoutBounds;assert.ok(b.x>=0&&b.y>=0&&b.x+b.width<=stage.clientWidth+.01&&b.y+b.height<=stage.clientHeight+.01,`${style} v${compositionIteration} bounds`);}
  if(compositionIteration===3&&width===760){layouts.set(style,JSON.stringify(nodes.map(n=>[n.textContent,Math.round(n.layoutBounds.x),Math.round(n.layoutBounds.y)])));if(style==="Spotlight")assert.equal(nodes.length,1);if(style==="Spider-Verse")assert.ok(nodes.length>=4,"comic page preserves multiple source words");}
 }
 assert.equal(new Set(layouts.values()).size,6,"six different measured reading geometries");
 for(const value of [0,4,1.2,"3"])assert.equal(protocol.validatePublication(publication(100,{compositionIteration:value}),100),null);
});

test("browser timing presents four clear levels without claiming measured vocal accuracy",async()=>{
 const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});
 for(const [timing,label]of [["word","Exact word by word sync"],["estimated","Estimated word by word sync"],["line","Line by line sync"],["untimed","Only lyrics text"]]){
  const extra=timing==="untimed"?{lines:[{text:"Original untimed line",start:0,end:0,words:[]}]}:{};panel.updatePublication(publication(100,{timing,revision:"level-"+timing,...extra}));h.tick();const badge=h.find(host.shadowRoot,n=>n.className==="badge");assert.equal(badge.textContent,label);if(timing==="word")assert.ok(badge.title.includes("accuracy has not been measured"));
 }
});


test("new stage directions retain nine cumulative bounded vector additions and a multiword comic phrase",async()=>{
 const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});
 const words=["we","dance","through","the","night","together"].map((text,i)=>({text,start:i,end:i+1}));
 for(const style of ["Spider-Verse","Blue Lock","Fullmetal Alchemist","Michael Jackson"])for(let pass=1;pass<=10;pass++){
  h.resize(760,760);h.video.currentTime=2.3;panel.updatePublication(publication(100,{style,styleRefinement:pass,revision:`directions-${style}-${pass}`,timingOffset:0,lines:[{text:words.map(x=>x.text).join(" "),start:0,end:6,words}]}));h.tick();
  const art=h.find(host.shadowRoot,n=>n.className==="performance-art");assert.equal(art.children.filter(n=>!n.hidden).length,pass-1,`${style} v${pass} distinct original additions`);
  const stage=h.find(host.shadowRoot,n=>n.className==="stage"),nodes=stage.children.filter(n=>n.classList.contains("scene-word")&&!n.classList.contains("retired")),current=nodes.find(n=>n.classList.contains("current"));assert.equal(current.textContent,"through");
  if(style==="Spider-Verse"&&pass>=2){assert.equal(host.getAttribute("data-direction"),"phrase-comic");const other=nodes.find(n=>n.textContent==="dance");assert.ok(other);assert.ok(parseFloat(current.style.fontSize)/parseFloat(other.style.fontSize)<=1.07,"current ink accents a coherent phrase instead of hero-sizing one word");}
 }
 h.video.paused=true;panel.updatePlayback({connected:true,mediaId:"track-a",paused:true});h.tick();assert.equal(h.frameCount,0,"paused panel retires animation frames");
});


test("scene passes are bounded independently and five actor scenes cache vectors across cue packets",async()=>{
 const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
 panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});h.video.currentTime=2.9;
 for(const style of ["Naruto","Fullmetal Alchemist","Divide Ink","Michael Jackson","Sharks"])for(let pass=1;pass<=10;pass++){
  panel.updatePublication(publication(100,{style,sceneRefinement:pass,revision:`scenes-${style}-${pass}`}));h.tick();
  assert.equal(host.getAttribute("data-scene"),String(pass));
  const art=h.find(host.shadowRoot,n=>n.className==="loop-art");
  assert.equal(art.children.length,9);assert.equal(art.children.filter(n=>!n.hidden).length,Math.max(0,pass-(style==="Fullmetal Alchemist"?1:2)));
  const builds=art.dataset.builds,children=[...art.children];h.tick();assert.equal(art.dataset.builds,builds,"clock-only packet must reuse vector masks");assert.deepEqual(art.children,children,"clock-only frame keeps actor DOM");
  assert.ok(Number(art.dataset.cache)<=64);assert.equal(art.dataset.running,"false","Reduced Motion never advances actor clock");
 }
 for(const sceneRefinement of [0,11,1.1,"10",null])assert.equal(protocol.validatePublication(publication(100,{sceneRefinement}),100),null);
 assert.ok(protocol.validatePublication(publication(100),100),"old publication defaults to final scene without new wire field");
 h.video.paused=true;panel.updatePlayback({connected:true,mediaId:"track-a",paused:true});h.tick();assert.equal(h.frameCount,0);
});

test("lyric-associated art uses deterministic nearby words, preserves unknown text, and bounds its wire pass",()=>{
 for(const [word,category]of [["LOVE","heart"],["castle","home"],["running","road"],["stars","sky"],["bright","fire"],["dance","music"],["tomorrow","time"],["rain","water"],["free","flight"],["sunflower","flower"],["愛","heart"],["風","flight"],["दिल","heart"]])assert.equal(protocol.wordArtCategory(word),category);
 assert.equal(protocol.wordArtCategory("the","we love the castle",2),"heart","equidistant meaningful word follows source order");
 assert.equal(protocol.wordArtCategory("the","we love the castle",3),"home","closest meaningful token supplies drawing");
 assert.equal(protocol.wordArtCategory("unknown","nonsense xyz",0),"abstract","no invented lexical meaning for unknown lyrics");
 for(const bad of [0,11,1.5,"10",null])assert.equal(protocol.validatePublication(publication(100,{wordArtRefinement:bad}),100),null);
 for(let pass=1;pass<=10;pass++)assert.ok(protocol.validatePublication(publication(100,{wordArtRefinement:pass,sceneRefinement:1,styleRefinement:2}),100));
});

test("Divide, Punk and Sunflower retain bounded word-art actors and independent ten-stage settings",async()=>{
 const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
 panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});h.video.currentTime=2.3;
 const words=["we","carry","love","home","through","rain"].map((text,i)=>({text,start:i,end:i+1}));
 for(const style of ["Divide Ink","Punk Rocker","Sunflower"])for(let pass=1;pass<=10;pass++){
  panel.updatePublication(publication(100,{style,wordArtRefinement:pass,revision:`word-art-${style}-${pass}`,timingOffset:0,lines:[{text:words.map(x=>x.text).join(" "),start:0,end:6,words}]}));h.tick();
  assert.equal(host.getAttribute("data-word-art"),String(pass));assert.equal(host.getAttribute("data-word-paint")!==null,style==="Divide Ink"&&pass>=2);
  const art=h.find(host.shadowRoot,n=>n.className==="word-art");assert.equal(art.children.length,10);assert.equal(art.hidden,pass<2);
  if(pass>=2){assert.ok(Number(art.dataset.cache)<=128);const builds=art.dataset.builds,children=[...art.children];h.tick();assert.equal(art.dataset.builds,builds,"clock-only frame reuses vector masks");assert.deepEqual(art.children,children,"actor DOM retained");}
  if(style==="Divide Ink"&&pass>=3)assert.equal(art.dataset.semantic,"heart");
  if(style==="Divide Ink"&&pass>=2){const phrasePaint=h.find(host.shadowRoot,n=>n.className==="paint-art");assert.ok(phrasePaint.children.every(n=>n.hidden),"active-word paint retires all old phrase-wide black brush rows");}
  if(style!=="Divide Ink"&&pass>=2)assert.equal(art.children.filter(n=>!n.hidden).length,Math.min(8,pass-1));
 }
 const css=host.shadowRoot.textContent;assert.ok(css.includes(':host([data-word-paint]) .scene-word.current::after{display:none!important;content:none!important}'));assert.ok(css.includes('background:var(--accent)!important'));
});


test("timed gaps retain the last cue for two song seconds, then symbols",()=>{
  const cues=[{text:"last",start:1,end:2,lineID:0},{text:"next",start:10,end:11,lineID:1}];
  const original=structuredClone(cues);
  assert.equal(protocol.lyricRestHoldDuration,2);
  for(const [position,kind,index]of [[0,"symbols",-1],[1,"active",0],[1.999,"active",0],[2,"hold",0],[3.999,"hold",0],[4,"symbols",0],[9.999,"symbols",0],[10,"active",1],[11,"hold",1],[12.999,"hold",1],[13,"symbols",1],[300,"symbols",1]]){
    const result=protocol.timedPresentation(cues,position);
    assert.equal(result.kind,kind,`position ${position}`);assert.equal(result.index,index);
  }
  assert.equal(protocol.timedPresentation([cues[0],{...cues[1],start:3,end:4}],3).kind,"active","a real next cue wins before the hold deadline");
  for(const position of [NaN,Infinity,-Infinity])assert.equal(protocol.timedPresentation(cues,position).kind,"symbols");
  assert.equal(protocol.timedPresentation([],4).kind,"symbols");
  for(const cue of [{text:"bad",start:1,end:Infinity},{text:"zero",start:2,end:2},{text:"backwards",start:2,end:1},{text:"invalid start",start:NaN,end:2}])
    assert.equal(protocol.timedPresentation([cue],2.5).kind,"symbols","invalid/zero timed spans cannot become held active cues");
  assert.ok(protocol.validatePublication(publication(100,{timing:"untimed",lines:[{text:"Untimed text",start:0,end:0,words:[]}]}),100),"untimed 0/0 transport remains valid");
  assert.equal(protocol.activeIndex(cues,2),-1,"visual holding never adds actual provider-active time");
  assert.deepEqual(cues,original,"presentation never edits provider timing/text");
});

const restLines=()=>[
  {text:"Hold this Japanese 日本語 sentence",start:1,end:9,words:[{text:"Hold",start:1,end:1.5},{text:"this",start:1.5,end:2}]},
  {text:"Next real cue",start:10,end:11,words:[{text:"Next",start:10,end:10.5},{text:"real cue",start:10.5,end:11}]}
];
const liveSceneWords=stage=>stage.children.filter(node=>node.classList.contains("scene-word")&&!node.classList.contains("retired"));
const wordGeometry=nodes=>nodes.map(node=>({text:node.textContent,bounds:{...node.layoutBounds},transform:node.style.transform,font:node.style.fontSize,opacity:node.style.opacity,current:node.classList.contains("current")}));

test("all17 browser styles retain active word nodes and frozen endpoint geometry, then bounded symbols",async()=>{
  for(const style of protocol.styles)for(const [width,height]of [[240,240],[720,520]]){
    const h=await panelHarness({reducedMotion:false}),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
    const value=publication(100,{style,timingOffset:0,lines:restLines(),revision:`rest-${style}-${width}`}),source=structuredClone(value);
    h.video.currentTime=1.999;panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});panel.updatePublication(value);h.resize(width,height);h.tick();
    const stage=h.find(host,n=>n.className==="stage"),scroller=h.find(host,n=>n.className==="lines");
    const activeNodes=liveSceneWords(stage),art=stage.children.filter(n=>!n.classList.contains("scene-word")&&n.className!=="edge");
    const badge=h.find(host,n=>n.className==="badge").textContent,attribution=h.find(host,n=>n.className==="source-label").textContent;
    let heldGeometry;
    for(const position of [2,2.7,3.999]){
      h.video.currentTime=position;h.tick();
      assert.equal(host.getAttribute("data-rest-kind"),"hold");assert.equal(host.getAttribute("data-active-word"),"1");assert.equal(host.getAttribute("data-source-active-word"),"-1");
      assert.equal(h.find(host,n=>n.className==="badge").textContent,badge);assert.equal(h.find(host,n=>n.className==="source-label").textContent,attribution);
      for(const node of art)assert.ok(stage.children.includes(node),"style art stays mounted");
      if(style==="Simple"){
        assert.equal(stage.hidden,true);assert.equal(scroller.hidden,false);
        const line=h.find(host,n=>n.classList.contains("line")&&n.classList.contains("active"));
        assert.equal(line.textContent,value.lines[0].text);assert.equal(line.children.filter(n=>n.classList.contains("word"))[1].style["--progress"],"100%");
      }else{
        const nodes=liveSceneWords(stage);assert.deepEqual(nodes,activeNodes,`${style} never repacks the active sentence during the hold`);
        assert.equal(nodes.find(n=>n.classList.contains("current"))?.textContent,"this");assert.equal(stage.style["--word-progress"],"1");
        const geometry=wordGeometry(nodes);if(!heldGeometry)heldGeometry=geometry;else assert.deepEqual(geometry,heldGeometry,`${style} freezes active cue endpoint geometry/progress`);
      }
      assert.equal(host.getAttribute("data-playing"),"true");assert.ok(h.frameCount>0,"visible playing art keeps its display clock");
    }
    h.video.paused=true;panel.updatePlayback({connected:true,mediaId:"track-a",paused:true});h.tick();
    assert.equal(h.frameCount,0,`${style}: paused scene has no animation loop`);assert.equal(host.getAttribute("data-playing"),"false");
    h.advance(100.5);h.tick();assert.equal(host.getAttribute("data-rest-kind"),"hold","wall time cannot consume a paused hold");
    for(const position of [4,200,.5]){
      h.video.currentTime=position;panel.updatePlayback({connected:true,mediaId:"track-a",paused:true});h.tick();
      assert.equal(host.getAttribute("data-rest-kind"),"symbols");assert.equal(host.getAttribute("data-active-word"),"-1");assert.equal(stage.hidden,false);
      const nodes=liveSceneWords(stage);assert.equal(nodes.map(n=>n.textContent).join(""),"♫♪");assert.ok(nodes.every(n=>!n.classList.contains("current")));
      for(const node of nodes){const b=node.layoutBounds;assert.ok(b&&Object.values(b).every(Number.isFinite));assert.ok(b.x>=-.1&&b.y>=-.1&&b.x+b.width<=stage.clientWidth+.1&&b.y+b.height<=stage.clientHeight+.1,`${style}: symbols remain in the actual short panel`);}
      assert.equal(h.frameCount,0);
    }
    h.video.currentTime=2.1;h.tick();panel.updatePlayback({connected:true,mediaId:"track-a",paused:true});h.tick();
    assert.equal(host.getAttribute("data-rest-kind"),"hold","direct seek into a gap reconstructs the deterministic cue endpoint");assert.equal(host.getAttribute("data-active-word"),"1");
    h.video.currentTime=10.1;h.video.paused=false;panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});h.tick();
    assert.equal(host.getAttribute("data-rest-kind"),"active");assert.equal(host.getAttribute("data-active-word"),"2");assert.equal(host.getAttribute("data-source-active-word"),"2");
    if(style!=="Simple")assert.equal(liveSceneWords(stage).find(n=>n.classList.contains("current"))?.textContent,"Next");
    assert.deepEqual(value,source,"gap display leaves source timeline and accuracy unchanged");
    const early=restLines();early[1]={text:"Next real cue",start:3,end:3.8,words:[{text:"Next",start:3,end:3.8}]};
    h.video.currentTime=2.7;panel.updatePublication(publication(100.5,{style,timingOffset:0,lines:early,revision:`early-${style}-${width}`}));h.tick();assert.equal(host.getAttribute("data-rest-kind"),"hold");
    h.video.currentTime=3;h.tick();assert.equal(host.getAttribute("data-rest-kind"),"active","a source cue preempts the remaining hold immediately");assert.equal(host.getAttribute("data-active-word"),"2");
  }
});

test("browser hold threshold follows the corrected media clock through pause, seek and resume",async()=>{
  const h=await panelHarness({reducedMotion:false}),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
  const value=publication(100,{style:"Naruto",timingOffset:.2,lines:restLines()});
  h.video.currentTime=3.799;panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});panel.updatePublication(value);h.tick();
  assert.equal(host.getAttribute("data-rest-kind"),"hold");
  h.video.paused=true;panel.updatePlayback({connected:true,mediaId:"track-a",paused:true});h.tick();assert.equal(h.frameCount,0);
  h.advance(100.5);h.tick();assert.equal(host.getAttribute("data-rest-kind"),"hold");
  h.video.currentTime=3.8;panel.updatePlayback({connected:true,mediaId:"track-a",paused:true});h.tick();
  assert.equal(host.getAttribute("data-rest-kind"),"symbols","the exact corrected end+2 deadline also applies to paused seeks");assert.equal(h.frameCount,0);
  h.video.currentTime=10;h.video.paused=false;panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});h.tick();
  assert.equal(host.getAttribute("data-rest-kind"),"active");assert.equal(host.getAttribute("data-active-word"),"2");assert.ok(h.frameCount>0);
  h.video.currentTime=1;h.tick();assert.equal(host.getAttribute("data-rest-kind"),"active","backward seek restores a real source cue immediately");
});

test("missing timelines show styled symbols but untimed selectable text remains untouched",async()=>{
  for(const style of protocol.styles){
    const h=await panelHarness(),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
    panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});
    panel.updatePublication(publication(100,{style,status:"unavailable",timing:"none",timingOffset:0,lines:[],revision:`empty-${style}`}));h.resize(240,240);h.tick();
    assert.equal(host.getAttribute("data-rest-kind"),"symbols");assert.equal(host.getAttribute("data-active-word"),"-1");
    const stage=h.find(host,n=>n.className==="stage");assert.equal(stage.hidden,false);assert.equal(liveSceneWords(stage).map(n=>n.textContent).join(""),"♫♪");
    assert.equal(h.find(host,n=>n.className==="badge").textContent,"Mac Beats");assert.equal(h.find(host,n=>n.className==="source-label").textContent,"");
    panel.updatePublication(publication(100,{style,status:"loading",timing:"word",timingOffset:0,lines:restLines(),revision:`loading-${style}`}));h.tick();
    assert.equal(host.getAttribute("data-rest-kind"),"symbols","a pending publication cannot animate stale cue text");
    panel.updatePublication(publication(100,{style,timing:"untimed",timingOffset:0,lines:[{text:"原文 lyrics remain selectable",start:0,end:0,words:[]}],revision:`plain-${style}`}));h.tick();
    assert.equal(host.getAttribute("data-rest-kind"),null);assert.equal(host.getAttribute("data-source-active-word"),null);assert.equal(h.frameCount,0);assert.equal(stage.hidden,true);
    const line=h.find(host,n=>n.classList.contains("line"));assert.equal(line.textContent,"原文 lyrics remain selectable");assert.equal(line.classList.contains("active"),false);
    assert.equal(h.find(host,n=>n.className==="badge").textContent,"Only lyrics text");
  }
});


const allNodes=node=>[node,...(node.children||[]).flatMap(allNodes),...(node.shadowRoot?allNodes(node.shadowRoot):[])];
const retiringBank=(h,host)=>h.find(host,node=>node.className==="handoff-retiring");

test("17 finite browser handoffs have native-matched names and distinct vector/motion signatures",()=>{
  assert.equal(protocol.handoffRecipes.length,17);assert.deepEqual(protocol.handoffRecipes.map(r=>r.style),protocol.styles);
  for(const key of ["name","path"])assert.equal(new Set(protocol.handoffRecipes.map(r=>r[key])).size,17,key+" is unique");
  assert.equal(new Set(protocol.handoffRecipes.map(r=>JSON.stringify(r.motion))).size,17,"geometry does not reduce to a generic fade");
  for(const recipe of protocol.handoffRecipes){assert.ok(recipe.duration>=.4&&recipe.duration<=.65);assert.equal(recipe.motion.length,5);assert.ok(recipe.motion.every(Number.isFinite));assert.ok(!/[<>]/.test(recipe.path));}
  for(const recipe of protocol.handoffRecipes)for(const [width,height]of [[212,140],[692,420]])for(const p of [0,.1,.25,.5,.75,.999,1]){
    const pose=protocol.handoffPose(recipe,p,width,height);
    assert.ok([pose.x,pose.y,pose.scaleX,pose.scaleY,pose.rotation,pose.skew,pose.opacity].every(Number.isFinite));
    assert.ok(Math.abs(pose.x)<width*.2&&Math.abs(pose.y)<height*.2);assert.ok(pose.scaleX>=.5&&pose.scaleY>=.5&&pose.scaleX<=1.2&&pose.scaleY<=1.2);assert.ok(pose.opacity>=0&&pose.opacity<=1);
    assert.ok(!/NaN|Infinity/.test(pose.clipPath));if(p===0)assert.equal(pose.opacity,1);if(p===1)assert.equal(pose.opacity,0);
  }
  const pose=(name,p)=>protocol.handoffPose(protocol.handoffRecipes.find(r=>r.name===name),p,720,420);
  assert.ok(pose("EgoKick",.1).x<0&&pose("EgoKick",.6).x>0,"ego kick winds up before accelerating");
  assert.ok(pose("BrushSweep",.5).clipPath.startsWith("polygon(")&&pose("HopeTear",.5).clipPath.startsWith("polygon("));assert.notEqual(pose("BrushSweep",.5).clipPath,pose("HopeTear",.5).clipPath,"paint and torn-paper wipes have different edges/directions");
  assert.ok(pose("WebRelease",.2).x>-720*.05*.2&&pose("WebRelease",.5).x<-720*.05*.5,"web tether has a damped pull/recoil");
  assert.ok(pose("SpikeArc",.5).scaleY<.85,"spike has a distinct curved squash");
  assert.ok(pose("SmokeSeal",.5).scaleX<.9&&pose("SmokeSeal",.5).rotation<-7,"smoke spirals inward");
  const marquee=protocol.handoffRecipes.find(r=>r.name==="MarqueeStep"),smooth=p=>p*p*p*(p*(p*6-15)+10);
  for(const p of [.25,.75])assert.ok(pose("MarqueeStep",p).y<marquee.motion[1]*420*smooth(p)-1,"marquee contains two separate heel lifts");

  assert.deepEqual(protocol.handoffRecipes.map(r=>r.name),["QuietUnderline","WakeRoll","LensPinch","PrismBurst","StarScatter","BeamLift","SilkFold","BrushSweep","FinWake","MarqueeStep","PetalTurn","WebRelease","HopeTear","SpikeArc","EgoKick","SmokeSeal","AlchemyGate"]);
});

test("all17 styles retain one finite outgoing bank with visible intermediate handoffs and immediate real cues",async()=>{
 for(const style of protocol.styles)for(const [width,height]of [[240,240],[720,520]]){
  const h=await panelHarness({reducedMotion:false}),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel,recipe=protocol.handoffRecipe(style);
  const lines=restLines();lines[1]={text:"Next real cue",start:5,end:6,words:[{text:"Next",start:5,end:5.5},{text:"real cue",start:5.5,end:6}]};
  const value=publication(100,{style,timingOffset:0,lines,revision:`handoff-${style}-${width}`}),original=structuredClone(value);
  h.video.currentTime=1.999;panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});panel.updatePublication(value);h.resize(width,height);h.tick();
  const stage=h.find(host,n=>n.className==="stage"),scroller=h.find(host,n=>n.className==="lines"),badge=h.find(host,n=>n.className==="badge").textContent,source=h.find(host,n=>n.className==="source-label").textContent;
  h.video.currentTime=2;h.tick();assert.equal(host.getAttribute("data-handoff"),null,"the2s held cue itself does not begin a handoff");
  h.advance(102);h.video.currentTime=4;h.tick();assert.equal(host.getAttribute("data-handoff"),recipe.name);assert.equal(host.getAttribute("data-rest-kind"),"symbols");
  const bank=retiringBank(h,host),outgoing=style==="Simple"?scroller:bank;
  assert.ok(outgoing);assert.equal(Number(outgoing.style.opacity),1,"the departing word is still visible on the exact boundary");
  if(style==="Simple"){assert.equal(scroller.hidden,false);assert.equal(stage.hidden,false);assert.equal(scroller.getAttribute("aria-hidden"),"true");assert.equal(scroller.inert,true);assert.ok(h.find(scroller,n=>n.classList.contains("line")&&n.classList.contains("active")));}
  else{assert.ok(bank.textContent.includes("this"));assert.equal(bank.getAttribute("aria-hidden"),"true");assert.equal(bank.inert,true);assert.ok(bank.children.length<=64);}
  const children=bank?[...bank.children]:[...scroller.children],motif=h.find(host,n=>n.className==="handoff-motif");assert.ok(motif.style.maskImage.includes(encodeURIComponent(recipe.path)));
  h.advance(102+recipe.duration*.5);h.tick();
  assert.ok(Number(outgoing.style.opacity)>.1&&Number(outgoing.style.opacity)<.9,"retirement has a visible intermediate state");
  assert.ok(liveSceneWords(stage).every(n=>Number(n.style.opacity)>0),"icons become visible before the word is gone");
  assert.ok(Number(motif.style.opacity)>0);assert.ok(outgoing.style.transform.includes("scale("));
  assert.deepEqual(bank?[...bank.children]:[...scroller.children],children,"clock frames reuse the same retained DOM");
  if(bank)assert.ok(allNodes(bank).every(n=>!["scene-art","theme-motif","composition-art","refinement-art","performance-art","loop-art","word-art"].includes(n.className)),"the shared art hierarchy is never cloned or faded");
  assert.ok(h.frameCount<=1,"handoff reuses the existing single display loop");
  assert.equal(allNodes(host).filter(n=>n.className==="handoff-retiring").length,style==="Simple"?0:1);
  const ids=allNodes(host).map(n=>n.id||n.getAttribute?.("id")).filter(Boolean);assert.equal(new Set(ids).size,ids.length,"retirement adds no duplicateIDs");
  assert.equal(h.find(host,n=>n.className==="badge").textContent,badge);assert.equal(h.find(host,n=>n.className==="source-label").textContent,source);
  const end=102+recipe.duration+.001;h.advance(end);h.tick();assert.equal(host.getAttribute("data-handoff"),null);assert.equal(retiringBank(h,host),null);assert.equal(h.find(host,n=>n.className==="handoff-motif"),null);
  if(style==="Simple")assert.equal(scroller.hidden,true);
  h.advance(103);h.video.currentTime=5;h.tick();assert.equal(host.getAttribute("data-handoff"),recipe.name);assert.equal(host.getAttribute("data-source-active-word"),"2");
  const noteBank=retiringBank(h,host);assert.ok(noteBank?.textContent.includes("♫"));assert.equal(noteBank.style.zIndex,"1","returning notes are below live typography");
  if(style==="Simple"){assert.equal(scroller.hidden,false);assert.equal(scroller.style.zIndex,"5");assert.equal(scroller.style.opacity,"");}
  else{const current=liveSceneWords(stage).find(n=>n.classList.contains("current"));assert.equal(current?.textContent,"Next");assert.equal(current.style.opacity,"1","real lyric is fully visible on the first return frame");assert.ok(current.classList.contains("handoff-immediate"));}
  h.advance(103.15);h.tick();assert.ok(Number(noteBank.style.opacity)>0&&Number(noteBank.style.opacity)<1);assert.equal(host.getAttribute("data-source-active-word"),"2");
  h.advance(103.301);h.tick();assert.equal(retiringBank(h,host),null);assert.equal(host.getAttribute("data-handoff"),null);
  if(style==="Simple")assert.equal(stage.hidden,true);
  assert.deepEqual(value,original,"handoffs never modify source timing/text");
 }
});

test("early real cues discard held-word ghosts and rebase only the currently visible icons",async()=>{
 for(const style of protocol.styles){
  const h=await panelHarness({reducedMotion:false}),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
  const lines=restLines();lines[1]={text:"Next",start:4.2,end:5.2,words:[{text:"Next",start:4.2,end:5.2}]};
  h.video.currentTime=1.999;panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});panel.updatePublication(publication(100,{style,timingOffset:0,lines}));h.tick();
  h.advance(102);h.video.currentTime=4;h.tick();h.advance(102.1);h.tick();
  const previous=retiringBank(h,host),stage=h.find(host,n=>n.className==="stage"),icon=liveSceneWords(stage)[0],alpha=icon.style.opacity,translation=icon.style.translate;
  h.video.currentTime=4.2;h.tick();
  const next=retiringBank(h,host);assert.ok(next);assert.notEqual(next,previous);assert.ok(!next.textContent.includes("this")&&!next.textContent.includes("Hold"),"previous outgoing lyric cannot survive cue recovery");
  assert.equal(next.children[0].style.opacity,alpha,"return capture starts at the icons' actual visible opacity");assert.equal(next.children[0].style.translate,translation,"return capture preserves the partial incoming pose");
  assert.equal(allNodes(host).filter(n=>n.className==="handoff-retiring").length,1);assert.equal(host.getAttribute("data-source-active-word"),"2");
  if(style!=="Simple")assert.equal(liveSceneWords(stage).find(n=>n.classList.contains("current"))?.style.opacity,"1");
  h.video.currentTime=4.21;h.tick();assert.equal(retiringBank(h,host),next,"ordinary source frames do not restart the retirement");
  h.advance(102.401);h.tick();assert.equal(retiringBank(h,host),null);
 }
});

test("handoffs release retained DOM on every interruption and never own a second animation timer",async()=>{
 for(const testedStyle of ["Simple","Naruto"])for(const reason of ["pause","hidden","resize","reduced","style","default","mismatch","ad","expiry","untimed","unmount","seeking","jump"]){
  const h=await panelHarness({reducedMotion:false}),target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel,value=publication(100,{style:testedStyle,timingOffset:0,lines:restLines()});
  h.video.currentTime=1.999;panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});panel.updatePublication(value);h.tick();h.advance(102);h.video.currentTime=4;h.tick();assert.ok(host.getAttribute("data-handoff"));
  if(reason==="pause"){h.video.paused=true;panel.updatePlayback({connected:true,mediaId:"track-a",paused:true});}
  if(reason==="hidden")h.visible(false);
  if(reason==="resize")h.resize(250,250);
  if(reason==="reduced")h.motion(true);
  if(reason==="style")panel.updatePublication({...value,style:"Blue Lock",revision:"other-style"});
  if(reason==="default")panel.updatePublication({...value,mode:"default",revision:"default"});
  if(reason==="mismatch")panel.updatePlayback({connected:true,mediaId:"other"});
  if(reason==="ad")panel.updatePlayback({connected:true,mediaId:"track-a",isAdvertisement:true});
  if(reason==="expiry")h.advance(109);
  if(reason==="untimed")panel.updatePublication({...value,timing:"untimed",lines:[{text:"Selectable text",start:0,end:0,words:[]}],revision:"untimed"});
  if(reason==="seeking")h.video.seeking=true;
  if(reason==="jump")h.video.currentTime=40;
  if(reason==="unmount")h.target("MUSIC_PAGE_TYPE_TRACK_RELATED");
  h.tick();assert.equal(retiringBank(h,host),null,reason);assert.equal(h.find(host,n=>n.className==="handoff-motif"),null,reason);assert.equal(host.getAttribute("data-handoff"),null,reason);
  if(["pause","hidden","default","mismatch","ad","expiry","untimed","unmount"].includes(reason))assert.equal(h.frameCount,0,reason+" leaves no transition clock");
 }
});


test("projected Sunflower banks preserve their ancestor lens and high-rate continuous clocks",async()=>{
 const h=await panelHarness({reducedMotion:false,computedStyle:node=>({...node.style,opacity:node.style.opacity||"1",perspective:node.classList.contains("stage")?"850px":"none",perspectiveOrigin:"360px 210px",lineHeight:"18px"})});
 const target=h.target("MUSIC_PAGE_TYPE_TRACK_LYRICS"),host=target.children[0],panel=h.context.macBeatsLyricsPanel;
 h.video.playbackRate=2;h.video.currentTime=2;panel.updatePlayback({connected:true,mediaId:"track-a",paused:false});panel.updatePublication(publication(100,{style:"Sunflower",timingOffset:0,lines:restLines()}));h.tick();
 h.advance(101);h.video.currentTime=4;h.tick();
 const bank=retiringBank(h,host);assert.ok(bank,"two song seconds in one wall second is continuous at2x");assert.equal(bank.style.perspective,"850px");assert.equal(bank.style.perspectiveOrigin,"360px 210px");
 assert.ok(bank.children.every(node=>!node.style.lineHeight),"computed line-height must not replace unitless inherited pseudo/letter line boxes");
 h.video.currentTime=40;h.tick();assert.equal(retiringBank(h,host),null,"a far seek settles instead of animating unrelated held text");
});
