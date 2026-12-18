import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs/promises";
import vm from "node:vm";
const pageControlsSource=await fs.readFile(new URL("./page-controls.js",import.meta.url),"utf8");
import {normalizeSnapshot, selectTab, normalizeNativeLyrics, webSourceForURL, playbackPreference} from "./protocol.mjs";

const providers = [
  {origin:"https://open.spotify.com", source:"spotify-chrome", id:"spotify:track:abc123", link:"https://open.spotify.com/track/abc123", artwork:"https://i.scdn.co/image/art"},
  {origin:"https://music.apple.com", source:"apple-music-chrome", id:"apple-music:song:123456", link:"https://music.apple.com/us/album/song/111?i=123456", artwork:"https://is1-ssl.mzstatic.com/image/thumb/art"}
];
async function pageHarness(provider, {hasMedia=true, metadata=true}={}) {
  let wall=1000, monotonic=100, mediaPresent=hasMedia, ad=false, next=0, previous=0, originalPositionCalls=0, scopedLinkTitle=null;
  const messages=[], listeners=new Map(), mediaListeners=new Map(), timeouts=[];
  let interval, extraMedia=[];
  class Media {
    constructor() {Object.assign(this,{currentTime:25,duration:200,paused:false,ended:false,seeking:false,playbackRate:1.25,readyState:4});}
    play(){this.paused=false;return Promise.resolve();} pause(){this.paused=true;}
    addEventListener(name,fn){mediaListeners.set(name,fn);} removeEventListener(name){mediaListeners.delete(name);}
  }
  Media.HAVE_FUTURE_DATA=3;
  const media=new Media();
  const session={metadata: metadata ? {title:"Song 日本語",artist:"Artist",album:"Album",artwork:[{src:provider.artwork}]} : null,
    playbackState:"playing",setPositionState(){originalPositionCalls++;},setActionHandler(){}};
  const button=callback=>({disabled:false,getAttribute(){return null;},click:callback});
  const root={querySelector(selector){
    if(selector.includes("a["))return {href:provider.link,textContent:scopedLinkTitle ?? session.metadata?.title ?? ""};
    if(selector.includes("control-button-skip-forward")||selector.includes("next-button"))return button(()=>{next++;session.metadata.title="Next song "+next;});
    if(selector.includes("control-button-skip-back")||selector.includes("previous-button"))return button(()=>{previous++;session.metadata.title="Previous song "+previous;});
    return null;
  }};
  const document={querySelectorAll(selector){if(selector==="audio, video")return [...(mediaPresent?[media]:[]),...extraMedia];return [];},querySelector(selector){
    if(selector.includes("ad-slot")||selector.includes("advertisement")) return ad?{}:null;
    if(selector.includes("control-button-skip-forward")||selector.includes("next-button"))return button(()=>next++);
    if(selector.includes("control-button-skip-back")||selector.includes("previous-button"))return button(()=>previous++);
    if(selector.includes("now-playing-widget")||selector.includes("amp-chrome-player"))return root;
    return null;
  },addEventListener(name,fn){listeners.set(name,fn);}};
  const window={postMessage(value){messages.push(value);},addEventListener(name,fn){listeners.set(name,fn);}};
  class ClockDate extends Date {static now(){return wall*1000;}}
  vm.runInNewContext(pageControlsSource+"\n"+await fs.readFile(new URL("./web-probe.js",import.meta.url),"utf8"),{
    window,document,navigator:{mediaSession:session},location:{origin:provider.origin,href:provider.origin+"/"},
    HTMLMediaElement:Media,URL,Date:ClockDate,performance:{now:()=>monotonic*1000},WeakRef,Reflect,
    setInterval(fn){interval=fn;},setTimeout(fn){timeouts.push(fn);}
  });
  return {media,session,messages,listeners,mediaListeners, latest:()=>messages.filter(m=>m.snapshot).at(-1).snapshot,
    step(seconds,position=media.currentTime){monotonic+=seconds;wall+=seconds;media.currentTime=position;interval();},
    setMedia(value){mediaPresent=value;},setExtraMedia(value){extraMedia=value;},setAd(value){ad=value;},setLinkTitle(value){scopedLinkTitle=value;},flush(){while(timeouts.length)timeouts.shift()();},
    clicks:()=>({next,previous}),originalPositionCalls:()=>originalPositionCalls,
    async command(id,action,value,overrides={}){
      const command={id,action,createdAt:wall,mediaId:provider.id,...(value===undefined?{}:{value}),...overrides};
      listeners.get("message")({source:window,origin:provider.origin,data:{channel:"verciclone-command-v1",command}});
      await new Promise(resolve=>setImmediate(resolve));
      return messages.filter(m=>m.commandResult?.id===id).at(-1)?.commandResult;
    }};
}
for(const provider of providers) {
  test(`${provider.source}: real media clock, metadata, artwork, seek revisions, stalls, ads, replacement and pagehide`,async()=>{
    const h=await pageHarness(provider);let s=h.latest();
    assert.equal(s.source,provider.source);assert.equal(s.mediaId,provider.id);assert.equal(s.title,"Song 日本語");assert.equal(s.artist,"Artist");
    assert.equal(s.position,25);assert.equal(s.duration,200);assert.equal(s.playbackRate,1.25);assert.equal(s.paused,false);assert.equal(s.buffering,false);
    assert.equal(normalizeSnapshot(s,1,1000).artworkURL,provider.artwork);
    h.step(.2);assert.equal(h.latest().buffering,false);h.step(.2);assert.equal(h.latest().buffering,true);
    h.step(.5,26);assert.equal(h.latest().buffering,false);
    const revision=h.latest().clockRevision;h.step(.1,100);assert.ok(h.latest().clockRevision>revision);
    h.mediaListeners.get("waiting")({type:"waiting"});assert.equal(h.latest().buffering,true);
    h.mediaListeners.get("playing")({type:"playing"});assert.equal(h.latest().buffering,false);
    h.setAd(true);h.step(.1,101);assert.equal(h.latest().isAdvertisement,true);assert.equal((await h.command("ad","playPause")).ok,false);
    h.setAd(false);h.media.paused=true;h.step(.1);assert.equal(h.latest().paused,true);assert.equal(h.latest().buffering,false);
    h.setMedia(false);h.step(.1);assert.equal(h.latest().paused,true);assert.equal(h.latest().position,0);
    h.listeners.get("pagehide")();assert.equal(h.latest().connected,false);
  });
  test(`${provider.source}: controls are track-bound, finite, once-only, stale/foreign-safe and use public action handlers`,async()=>{
    const h=await pageHarness(provider);
    assert.equal((await h.command("seek","seekOffset",10)).ok,true);assert.equal(h.media.currentTime,35);
    assert.equal((await h.command("seek","seekOffset",10)).ok,true);assert.equal(h.media.currentTime,35);
    assert.equal((await h.command("clamp","seekTo",999)).ok,true);assert.equal(h.media.currentTime,200);
    assert.equal((await h.command("pause","playPause")).ok,true);assert.equal(h.media.paused,true);
    assert.equal((await h.command("play","playPause")).ok,true);assert.equal(h.media.paused,false);
    await h.command("next","next");await h.command("previous","previous");assert.deepEqual(h.clicks(),{next:1,previous:1});
    assert.equal((await h.command("old","seekTo",10,{createdAt:990})).ok,false);
    assert.equal((await h.command("other","seekTo",10,{mediaId:"wrong"})).ok,false);
    assert.equal((await h.command("nan","seekTo",NaN)).ok,false);
    assert.equal((await h.command("big","seekOffset",4000)).ok,false);
    assert.equal((await h.command("none","playPause",undefined,{mediaId:null})).ok,false);
    let action=0;h.session.setActionHandler("nexttrack",()=>{action++;h.session.metadata.title="Handler song "+action;});await h.command("next-handler","next");assert.equal(action,1);assert.equal(h.clicks().next,1);
    h.session.setActionHandler("nexttrack",null);await h.command("next-dom","next");assert.equal(h.clicks().next,2);
    const count=h.messages.length;h.listeners.get("message")({source:{},origin:provider.origin,data:{channel:"verciclone-command-v1",command:{id:"foreign",action:"playPause"}}});
    await new Promise(resolve=>setImmediate(resolve));assert.equal(h.messages.length,count);
  });
  test(`${provider.source}: explicit session pause and ambiguous preview clocks never become the song clock`,async()=>{
    const h=await pageHarness(provider);
    h.session.playbackState="paused";h.step(.1,26);assert.equal(h.latest().paused,true);
    h.session.playbackState="playing";
    const preview=new h.media.constructor();preview.duration=30;preview.currentTime=2;
    h.setExtraMedia([preview]);h.step(.1);assert.equal(h.latest().paused,true);assert.equal(h.latest().position,0);
    // Public duration binds the true200s song and excludes the30s preview.
    h.session.setPositionState({duration:200,position:26,playbackRate:1.25});h.flush();assert.equal(h.latest().paused,false);assert.equal(h.latest().position,26);
    h.media.duration=30;h.media.currentTime=3;h.step(.1);
    assert.ok(h.latest().position>26);assert.ok(h.latest().position<27); // publicclock, never preview.currentTime
    h.step(4.1);assert.equal(h.latest().paused,true);
  });
  test(`${provider.source}: no metadata/clock cannot appear playing; detached media is observed without retaining DOM; fresh public position state is bounded`,async()=>{
    const noMetadata=await pageHarness(provider,{metadata:false});assert.equal(noMetadata.latest().paused,true);
    const h=await pageHarness(provider,{hasMedia:false});assert.equal(h.latest().paused,true);
    h.session.setPositionState({duration:200,position:40,playbackRate:1});h.flush();assert.equal(h.originalPositionCalls(),1);assert.equal(h.latest().paused,false);assert.equal(h.latest().position,40);
    h.step(.5);assert.equal(h.latest().position,40.5);
    h.session.playbackState="paused";h.step(.5);assert.equal(h.latest().position,41);assert.equal(h.latest().paused,true);
    h.step(1);assert.equal(h.latest().position,41);
    h.session.playbackState="playing";h.step(.5);assert.equal(h.latest().position,41);
    h.step(4.1);assert.equal(h.latest().paused,true); // Never refresh a stalled public clock indefinitely.
    h.session.playbackState="paused";h.step(.1);h.session.playbackState="playing";h.step(.1);assert.equal(h.latest().paused,true);
    h.session.setPositionState({duration:200,position:60});h.flush();let seek;
    h.session.setActionHandler("seekto",details=>{seek=details.seekTime;h.session.setPositionState({duration:200,position:seek});});
    assert.equal((await h.command("public-seek","seekTo",80)).ok,true);assert.equal(seek,80);
    h.setLinkTitle("Song 日本語");h.session.metadata={title:"New song",artist:"Artist"};h.step(.1);assert.equal(h.latest().paused,true);assert.equal(h.latest().position,0);
    assert.match(h.latest().mediaId,new RegExp(`^${provider.source === "spotify-chrome" ? "spotify" : "apple-music"}:metadata:[a-f0-9]{8}$`));
    assert.notEqual(h.latest().mediaId,provider.id);
    await h.media.play();h.step(.1);assert.equal(h.latest().paused,false);assert.equal(h.latest().position,25);
  });
}

test("three exact origins/sources and provider-specific artwork stay bound; spoofed origins, credentials and unscoped IDs reject",()=>{
  for(const p of providers){const base={source:p.source,pageURL:p.origin+"/",mediaId:p.id,title:"Song",artist:"Artist",paused:false,sampledAt:100};
    assert.equal(normalizeSnapshot(base,1,100).source,p.source);
    for(const bad of [p.origin+".evil.test/",p.origin.replace("https:","http:") ,p.origin.replace("https://","https://user:password@")]) assert.equal(normalizeSnapshot({...base,pageURL:bad},1,100),null);
    assert.equal(normalizeSnapshot({...base,source:"youtube-music-chrome"},1,100),null);
    assert.equal(normalizeSnapshot({...base,mediaId:"unscoped"},1,100),null);
    assert.equal(normalizeSnapshot({...base,artworkURL:"https://lh3.googleusercontent.com/art"},1,100).artworkURL,null);
    assert.equal(normalizeNativeLyrics({}, {snapshot:normalizeSnapshot(base,1,100)},100),null);
  }
  assert.equal(webSourceForURL("https://sub.open.spotify.com"),null);
  assert.equal(webSourceForURL("https://open.spotify.com:444"),null);
});
test("favorite applies only among playing services, most recent start wins Automatic, receipt heartbeats preserve selection",()=>{
  const now=100;
  const entry=(id,p,started,paused=false)=>({snapshot:normalizeSnapshot({source:p.source,pageURL:p.origin+"/",mediaId:p.id,title:"Song",artist:"Artist",paused,sampledAt:100,sequence:1},id,100),receivedAt:100,startedAt:started});
  const youtube={origin:"https://music.youtube.com",source:"youtube-music-chrome",id:"yt-id"};
  const yt=entry(1,youtube,98),spotify=entry(2,providers[0],99),apple=entry(3,providers[1],97);
  const entries=new Map([[1,yt],[2,spotify],[3,apple]]);
  assert.equal(selectTab(entries,1,now,"automatic"),spotify);
  assert.equal(selectTab(entries,1,now,"youtubeMusic"),yt);
  assert.equal(selectTab(entries,2,now,"appleMusic"),apple);
  apple.snapshot.paused=true;assert.equal(selectTab(entries,3,now,"appleMusic"),spotify);
  spotify.startedAt=98;assert.equal(selectTab(entries,1,now,"automatic"),yt);
  yt.snapshot.paused=true;spotify.snapshot.paused=true;assert.equal(selectTab(entries,2,now,"appleMusic"),spotify);
});

test("explicit web endpoints differ from service and native preferences; buffering favorites yield to advancing playback",()=>{
  const make=(id,source,pageURL,startedAt)=>({snapshot:normalizeSnapshot({source,pageURL,documentID:`endpoint-${id}`,title:"Song",artist:"Artist",mediaId:source==="youtube-music-chrome"?"yt-id":source==="spotify-chrome"?"spotify:track:abc123":"apple-music:song:123456",paused:false,sampledAt:100,sequence:1},id,100),receivedAt:100,startedAt});
  const yt=make(1,"youtube-music-chrome","https://music.youtube.com/",99);
  const spotify=make(2,"spotify-chrome","https://open.spotify.com/",97);
  const apple=make(3,"apple-music-chrome","https://music.apple.com/",98);
  const entries=new Map([[1,yt],[2,spotify],[3,apple]]);
  for(const preference of ["spotify-chrome","apple-music-chrome"]){
    assert.equal(playbackPreference(preference),preference);
    const preferred=preference==="spotify-chrome"?spotify:apple;
    assert.equal(selectTab(entries,1,100,preference),preferred);
    preferred.snapshot.buffering=true;
    assert.equal(selectTab(entries,preferred.snapshot.tabId,100,preference),yt);
    preferred.snapshot.buffering=false;preferred.snapshot.paused=true;
    assert.equal(selectTab(entries,preferred.snapshot.tabId,100,preference),yt);
    preferred.snapshot.paused=false;
  }
  for(const preference of ["spotify-app","apple-music-app"]){
    assert.equal(playbackPreference(preference),preference);
    assert.equal(selectTab(entries,2,100,preference),yt,"A native app preference must not force its older web mirror");
  }
  spotify.snapshot.buffering=true;apple.snapshot.buffering=true;yt.snapshot.paused=true;
  assert.equal(selectTab(entries,2,100,"spotify-chrome"),yt,"Clean paused tab precedes a stalled favorite when nothing advances");
});

test("worker rejects cross-provider sender spoofing and responds immediately to native preferred-service changes",async()=>{
  const priorChrome=globalThis.chrome,priorInterval=globalThis.setInterval,handlers={},sent=[],deliveries=[];
  const port={onMessage:{addListener(fn){handlers.native=fn;}},onDisconnect:{addListener(){}},postMessage(value){sent.push(value);}};
  globalThis.chrome={runtime:{id:"test",connectNative(){return port;},onMessage:{addListener(fn){handlers.page=fn;}}},
    tabs:{onRemoved:{addListener(fn){handlers.removed=fn;}},onUpdated:{addListener(fn){handlers.updated=fn;}},async sendMessage(tabId,message,options){deliveries.push({tabId,message,options});return {id:message.command?.id,ok:true};}},action:{setBadgeText(){},setBadgeBackgroundColor(){}}};
  globalThis.setInterval=()=>{};
  try{
    await import(`./worker.mjs?multi-provider=${Math.random()}`);
    const publish=(id,p,sequence=1,paused=false,senderOverride={})=>handlers.page({type:"playback",snapshot:{source:p.source,pageURL:p.origin+"/",mediaId:p.id,title:"Song",artist:"Artist",paused,sequence,documentID:"probe-doc"}},
      {id:"test",frameId:0,tab:{id},url:p.origin+"/",documentId:`chrome-${id}`,...senderOverride});
    const yt={origin:"https://music.youtube.com",source:"youtube-music-chrome",id:"yt-id"};
    publish(1,yt);publish(2,providers[0]);publish(3,providers[1]);assert.equal(sent.at(-1).source,"apple-music-chrome");
    handlers.native({ok:true,playbackPreference:{preferredService:"youtubeMusic"}});assert.equal(sent.at(-1).source,"youtube-music-chrome");
    handlers.native({ok:true,playbackPreference:{preferredService:"spotify"}});assert.equal(sent.at(-1).source,"spotify-chrome");
    publish(2,providers[0],2,true);assert.equal(sent.at(-1).source,"apple-music-chrome");
    const count=sent.length;publish(4,providers[0],1,false,{url:providers[1].origin+"/"});assert.equal(sent.length,count);
    publish(4,providers[0],1,false,{frameId:1});assert.equal(sent.length,count);
    publish(4,providers[0],1,false,{documentLifecycle:"prerender"});assert.equal(sent.length,count);
    // Old document sequences and stale source samples remain rejected.
    publish(3,providers[1],1);assert.equal(sent.length,count);
    const command={id:"apple-control",createdAt:Date.now()/1000,tabId:3,documentID:"chrome-3",mediaId:providers[1].id,action:"playPause"};
    handlers.native({ok:true,command});await new Promise(resolve=>setImmediate(resolve));assert.equal(deliveries.at(-1).tabId,3);assert.equal(deliveries.at(-1).options.documentId,"chrome-3");
    handlers.native({ok:true,command});await new Promise(resolve=>setImmediate(resolve));assert.equal(deliveries.length,1);
    handlers.updated(3,{url:"https://open.spotify.com/"});assert.equal(sent.at(-1).source,"youtube-music-chrome");
    // Non-YouTube documents cannot request browser style/native-lyric actions.
    const before=sent.length;
    handlers.page({type:"lyricsPreference",mode:"default"},{id:"test",frameId:0,tab:{id:2},url:providers[0].origin+"/"},()=>{});
    assert.equal(sent.length,before);
  }finally{globalThis.chrome=priorChrome;globalThis.setInterval=priorInterval;}
});

test("manifest broadens only the two requested origins; new adapters do not inject a lyric panel outside YouTube",async()=>{
  const manifest=JSON.parse(await fs.readFile(new URL("./manifest.json",import.meta.url),"utf8"));
  assert.equal(manifest.version,"0.4.8");assert.deepEqual(manifest.permissions,["nativeMessaging"]);
  assert.deepEqual(manifest.host_permissions,["https://music.youtube.com/*","https://open.spotify.com/*","https://music.apple.com/*"]);
  for(const script of manifest.content_scripts.filter(value=>value.matches.includes("https://open.spotify.com/*"))){assert.ok(!script.js.includes("lyrics-panel.js"));assert.ok(!script.js.includes("native-lyrics.js"));}
});


test("worker start timestamps survive two-level preference selection, buffering and page spoofing; only a real resume renews them",async()=>{
  const priorChrome=globalThis.chrome,priorInterval=globalThis.setInterval,priorNow=Date.now,priorPerformance=globalThis.performance;
  let wall=1000,monotonic=100;const handlers={},sent=[];
  const port={onMessage:{addListener(fn){handlers.native=fn;}},onDisconnect:{addListener(){}},postMessage(value){sent.push(value);}};
  globalThis.chrome={runtime:{id:"test",connectNative(){return port;},onMessage:{addListener(fn){handlers.page=fn;}}},
    tabs:{onRemoved:{addListener(){}},onUpdated:{addListener(){}},async sendMessage(){return {ok:false};}},action:{setBadgeText(){},setBadgeBackgroundColor(){}}};
  globalThis.setInterval=()=>{};Date.now=()=>wall*1000;
  Object.defineProperty(globalThis,"performance",{value:{now:()=>monotonic*1000},configurable:true});
  const at=time=>{monotonic+=time-wall;wall=time;};
  try{
    await import(`./worker.mjs?start-order=${Math.random()}`);
    const yt={origin:"https://music.youtube.com",source:"youtube-music-chrome",id:"yt-id"};
    const publish=(id,p,sequence,paused=false,buffering=false)=>handlers.page({type:"playback",snapshot:{source:p.source,pageURL:p.origin+"/",mediaId:p.id,title:"Song",artist:"Artist",paused,buffering,sequence,sampledAt:wall,documentID:`probe-${id}`,playbackStartedAt:999999}},
      {id:"test",frameId:0,tab:{id},url:p.origin+"/",documentId:`chrome-${id}`});
    publish(1,yt,1);assert.equal(sent.at(-1).playbackStartedAt,1000);
    at(1005);publish(2,providers[0],1);assert.equal(sent.at(-1).playbackStartedAt,1005);
    // Keep both source samples fresh while the nativeapp can start at1010.
    at(1010);publish(1,yt,2);publish(2,providers[0],2);
    at(1012);handlers.native({ok:true,playbackPreference:{preferredService:"youtubeMusic"}});
    assert.equal(sent.at(-1).source,"youtube-music-chrome");assert.equal(sent.at(-1).playbackStartedAt,1000);
    at(1013);handlers.native({ok:true,playbackPreference:{preferredService:"automatic"}});
    assert.equal(sent.at(-1).source,"spotify-chrome");assert.equal(sent.at(-1).playbackStartedAt,1005);
    // Thus a native router comparing actualstart1010 still prefers thenativeapp.
    assert.ok(sent.at(-1).playbackStartedAt<1010);
    at(1013.2);publish(2,providers[0],3,false,true);assert.equal(sent.at(-1).source,"youtube-music-chrome");assert.equal(sent.at(-1).playbackStartedAt,1000);
    at(1013.4);publish(2,providers[0],4);assert.equal(sent.at(-1).playbackStartedAt,1005);
    at(1013.5);publish(2,providers[0],5,true);
    at(1013.6);publish(2,providers[0],6);assert.equal(sent.at(-1).playbackStartedAt,1013.6);
  }finally{globalThis.chrome=priorChrome;globalThis.setInterval=priorInterval;Date.now=priorNow;Object.defineProperty(globalThis,"performance",{value:priorPerformance,configurable:true});}
});
