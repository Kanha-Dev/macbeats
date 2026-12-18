import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs/promises";
import vm from "node:vm";
const source=await fs.readFile(new URL("./page-controls.js",import.meta.url),"utf8");
const config={root:"ytmusic-player-bar",next:'.next-button,#next-button,[data-testid="next-button"]',previous:'.previous-button,#previous-button,[data-testid="previous-button"]'};

class Element {
 constructor(tag="div",attributes={},children=[]){this.tagName=tag.toUpperCase();this.attributes=new Map(Object.entries(attributes));this.children=[];this.nodeType=1;this.style={display:"block",visibility:"visible",opacity:"1",pointerEvents:"auto"};this.hidden=false;this.inert=false;this.disabled=false;this.connected=true;this.clicks=0;this.callback=()=>{};this.append(...children);}
 append(...nodes){for(const node of nodes){node.parentNode=this;this.children.push(node);}}
 get parentElement(){return this.parentNode instanceof Element?this.parentNode:null;}
 get isConnected(){return this.connected&&(this.parentNode?.isConnected??true);}
 getRootNode(){let node=this;while(node.parentNode)node=node.parentNode;return node;}
 getAttribute(name){return this.attributes.get(name)??null;}hasAttribute(name){return this.attributes.has(name);}setAttribute(name,value){this.attributes.set(name,String(value));}
 getClientRects(){return this.hidden?[]:[{width:40,height:40}];}
 matches(selector){return selector.split(",").some(part=>{
  let s=part.trim();const attrs=[...s.matchAll(/\[([\w:-]+)(?:(\*?=)["']?([^"'\]]+)["']?)?\]/g)];s=s.replace(/\[[^\]]+\]/g,"");
  for(const[,name,operator,value]of attrs){const actual=this.getAttribute(name);if(actual===null||operator==="="&&actual!==value||operator==="*="&&!actual.includes(value))return false;}
  if(s.startsWith("#"))return this.getAttribute("id")===s.slice(1);if(s.startsWith("."))return(this.getAttribute("class")||"").split(/\s+/).includes(s.slice(1));return!s||s==="*"||this.tagName.toLowerCase()===s.toLowerCase();
 });}
 querySelectorAll(selector){return this.children.flatMap(node=>[...(node.matches?.(selector)?[node]:[]),...(node.querySelectorAll?.(selector)||[])]);}
 querySelector(selector){return this.querySelectorAll(selector)[0]||null;}
 click(){this.clicks++;this.callback();}
}
class Shadow {
 constructor(host,children=[]){this.host=host;this.children=[];for(const child of children){child.parentNode=this;this.children.push(child);}}
 querySelectorAll(selector){return Element.prototype.querySelectorAll.call(this,selector);}querySelector(selector){return this.querySelectorAll(selector)[0]||null;}
}
async function harness({root=new Element("ytmusic-player-bar"),earlyHandler}={}){
 const page=new Element("document",{},[root]),timers=new Map(),listeners=new Map(),observers=[];let timerID=0,registrations=0;
 const state={connected:true,mediaId:"track-a",title:"Song",artist:"Artist",position:30,isAdvertisement:false};
 const session={setActionHandler(name,callback){registrations++;if(name==="invalid")throw TypeError("unsupported action");return"native-result";}};
 if(earlyHandler)session.setActionHandler("nexttrack",earlyHandler);
 const document={querySelectorAll:selector=>page.querySelectorAll(selector),querySelector:selector=>page.querySelector(selector),addEventListener(name,fn){const set=listeners.get(name)||new Set();set.add(fn);listeners.set(name,set);},removeEventListener(name,fn){listeners.get(name)?.delete(fn);}};
 const context=vm.createContext({document,navigator:{mediaSession:session},Reflect,Promise,getComputedStyle:node=>node.style||{},setTimeout(fn,delay){timers.set(++timerID,{fn,delay});return timerID;},clearTimeout(id){timers.delete(id);},addEventListener:document.addEventListener.bind(document),removeEventListener:document.removeEventListener.bind(document),MutationObserver:class{constructor(fn){this.fn=fn;this.active=true;observers.push(this);}observe(){}disconnect(){this.active=false;}}});
 vm.runInContext(source,context);
 const controls=context.MacBeatsPageControls.create(session),read=()=>({...state});
 return{root,page,state,session,controls,read,timers,listeners,observers,registrations:()=>registrations,
  change(fn){fn();for(const observer of observers)if(observer.active)observer.fn([]);},
  event(name){for(const fn of listeners.get(name)||[])fn();},expire(){for(const timer of [...timers.values()])timer.fn();},
  async skip(action="next"){return controls.skip(action,config,read);}};
}
const next=attrs=>new Element("button",{class:"next-button",...attrs});
const previous=attrs=>new Element("button",{class:"previous-button",...attrs});

test("fresh-install DOM fallback skips hidden/disabled duplicates and targets the actual inner native button",async()=>{
 const hidden=next();hidden.hidden=true;const disabled=next({disabled:""});
 const inner=next({"aria-label":"Next song"}),host=new Element("yt-icon-button",{class:"next-button"},[inner]);
 const h=await harness({root:new Element("ytmusic-player-bar",{},[hidden,disabled,host])});assert.equal(h.root.querySelector(".next-button,#next-button"),hidden,"the old first-match path selected the hidden duplicate");inner.callback=()=>{h.state.mediaId="track-b";};
 assert.equal((await h.skip()).path,"player-button");assert.equal(inner.clicks,1);assert.equal(host.clicks,0);assert.equal(hidden.clicks,0);assert.equal(disabled.clicks,0);
 assert.equal(h.timers.size,0,"synchronous player confirmation needs no timer");
});

test("wrapper-only class, localized accessible name and open shadow button work without English labels",async()=>{
 const inner=new Element("button",{"aria-label":"Sonraki şarkı"}),host=new Element("yt-icon-button",{id:"next-button"});host.shadowRoot=new Shadow(host,[inner]);
 const h=await harness({root:new Element("ytmusic-player-bar",{},[host])});inner.callback=()=>{h.state.title="New song";};
 assert.equal((await h.skip()).path,"player-button");assert.equal(inner.clicks,1);assert.equal(host.clicks,0);
});

test("semantic fallback is scoped to the player and never clicks Next up or another page's next navigation",async()=>{
 const wrong=new Element("button",{"aria-label":"Next up"}),right=new Element("button",{"aria-label":"Next song (Shift+N)"});
 const h=await harness({root:new Element("ytmusic-player-bar",{},[wrong,right])});const external=next();h.page.append(external);right.callback=()=>{h.state.mediaId="track-b";};
 await h.skip();assert.equal(right.clicks,1);assert.equal(wrong.clicks,0);assert.equal(external.clicks,0);
});

test("public action handlers keep native registration semantics and give a DOM-independent path",async()=>{
 const h=await harness();let calls=0;
 assert.equal(h.session.setActionHandler("nexttrack",detail=>{assert.equal(detail.action,"nexttrack");calls++;h.state.mediaId="track-b";}),"native-result");
 assert.throws(()=>h.session.setActionHandler("invalid",()=>{}),/unsupported action/);
 assert.equal((await h.skip()).path,"media-session");assert.equal(calls,1);assert.equal(h.registrations(),2);
 h.session.setActionHandler("nexttrack",null);await assert.rejects(h.skip(),/Playback button unavailable/);
});

test("late injection cannot read pre-existing handlers and safely uses fresh DOM controls",async()=>{
 let inaccessible=0;const button=next(),h=await harness({root:new Element("ytmusic-player-bar",{},[button]),earlyHandler:()=>inaccessible++});
 button.callback=()=>{h.state.mediaId="track-b";};assert.equal((await h.skip()).path,"player-button");assert.equal(inaccessible,0);assert.equal(button.clicks,1);
});

test("visible disabled Previous reports unavailable and does not bypass a first-track boundary through a handler",async()=>{
 const button=previous({"aria-disabled":"true"}),h=await harness({root:new Element("ytmusic-player-bar",{},[button])});let handler=0;
 h.session.setActionHandler("previoustrack",()=>handler++);await assert.rejects(h.skip("previous"),/Previous track is unavailable/);assert.equal(button.clicks,0);assert.equal(handler,0);assert.equal(h.timers.size,0);
});

test("shadow-host disabled/inert/hidden state prevents synthetic clicks",async()=>{
 for(const flag of ["disabled","inert","hidden"]){const button=next(),host=new Element("yt-icon-button",{class:"next-button"});host.shadowRoot=new Shadow(host,[button]);if(flag==="disabled")host.setAttribute("disabled","");else host[flag]=true;
  const h=await harness({root:new Element("ytmusic-player-bar",{},[host])});await assert.rejects(h.skip());assert.equal(button.clicks,0,flag);}
});

test("asynchronous track confirmation follows mutation/media events and releases all finite resources",async()=>{
 const button=next(),h=await harness({root:new Element("ytmusic-player-bar",{},[button])});const pending=h.skip();
 assert.equal(button.clicks,1);assert.equal(h.timers.size,1);assert.ok(h.observers.some(o=>o.active));
 h.change(()=>{h.state.mediaId="track-b";});assert.equal((await pending).path,"player-button");assert.equal(h.timers.size,0);assert.ok(h.observers.every(o=>!o.active));assert.ok([...h.listeners.values()].every(set=>!set.size));
});

test("a real Previous restart succeeds without inventing a new track identity",async()=>{
 const button=previous(),h=await harness({root:new Element("ytmusic-player-bar",{},[button])});button.callback=()=>{h.state.position=0;};await h.skip("previous");assert.equal(button.clicks,1);assert.equal(h.state.mediaId,"track-a");
});

test("unconfirmed actions fail honestly without a second click or fallback invocation",async()=>{
 const button=next(),h=await harness({root:new Element("ytmusic-player-bar",{},[button])});let calls=0;h.session.setActionHandler("nexttrack",()=>calls++);
 const pending=h.skip();assert.equal(calls,1);assert.equal(button.clicks,0);assert.equal(h.timers.size,1);h.expire();await assert.rejects(pending,/did not confirm.*not repeated/);
 assert.equal(calls,1);assert.equal(button.clicks,0);assert.equal(h.timers.size,0);assert.ok(h.observers.every(o=>!o.active));
});

test("a rejecting public action is not followed by a duplicate DOM skip",async()=>{
 const button=next(),h=await harness({root:new Element("ytmusic-player-bar",{},[button])});h.session.setActionHandler("nexttrack",async()=>{throw Error("Provider denied skip");});
 await assert.rejects(h.skip(),/Provider denied skip/);assert.equal(button.clicks,0);assert.equal(h.timers.size,0);
});

test("Chrome declares helper before both MAIN probes without extra permissions or origin access",async()=>{
 const manifest=JSON.parse(await fs.readFile(new URL("manifest.json",import.meta.url),"utf8"));assert.equal(manifest.version,"0.4.8");assert.deepEqual(manifest.permissions,["nativeMessaging"]);
 for(const script of manifest.content_scripts.filter(s=>s.world==="MAIN")){assert.equal(script.js[0],"page-controls.js");assert.ok(script.js.includes("probe.js")||script.js.includes("web-probe.js"));}
});
