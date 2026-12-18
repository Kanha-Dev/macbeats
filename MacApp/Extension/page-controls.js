/* Public, browser-neutral player controls shared by all music adapters. */
(() => {
  "use strict";
  if (globalThis.MacBeatsPageControls) return;
  const ACTIONS=new Set(["play","pause","nexttrack","previoustrack","seekto","seekforward","seekbackward"]);
  const buttonSelector='button,input[type="button"],input[type="submit"],[role="button"],tp-yt-paper-icon-button,yt-icon-button';
  const all=(scope,selector)=>{
    try {const values=typeof scope?.querySelectorAll==="function"?Array.from(scope.querySelectorAll(selector)):[];if(values.length)return values.slice(0,256);const first=scope?.querySelector?.(selector);return first?[first]:[];}catch{return [];}
  };
  const parent=node=>node?.parentElement||node?.getRootNode?.()?.host||null;
  function visible(node) {
    if(!node||node.isConnected===false)return false;
    try{if(typeof node.getClientRects==="function"&&!node.getClientRects().length)return false;}catch{return false;}
    for(let item=node,count=0;item&&count++<40;item=parent(item)){
      if(item.hidden||item.inert||item.hasAttribute?.("hidden")||item.getAttribute?.("aria-hidden")==="true")return false;
      if(typeof getComputedStyle==="function"){
        const style=getComputedStyle(item);if(style.display==="none"||style.visibility==="hidden"||style.visibility==="collapse"||style.pointerEvents==="none"||style.opacity!==""&&Number(style.opacity)===0)return false;
      }
    }
    return true;
  }
  function disabled(node) {
    for(let item=node,count=0;item&&count++<40;item=parent(item)){
      if(item.disabled===true||item.hasAttribute?.("disabled")||String(item.getAttribute?.("aria-disabled")||"").toLowerCase()==="true")return true;
    }
    return false;
  }
  function scopes(root) {
    const result=[root],seen=new Set(result);
    for(let index=0;index<result.length&&result.length<32;index++){
      const current=result[index];
      for(const node of [current,...all(current,"*")].slice(0,512))if(node.shadowRoot&&!seen.has(node.shadowRoot)){seen.add(node.shadowRoot);result.push(node.shadowRoot);if(result.length>=32)break;}
    }
    return result;
  }
  function actionable(node) {
    const descendants=[...all(node,buttonSelector),...all(node.shadowRoot,buttonSelector)].filter(item=>typeof item.click==="function");
    if(descendants.length)return descendants;
    if(typeof node?.click==="function")return[node];
    for(let item=parent(node),count=0;item&&count++<8;item=parent(item))if(item.matches?.(buttonSelector)&&typeof item.click==="function")return[item];
    return [];
  }
  function semanticAction(node,action) {
    const label=String(node.getAttribute?.("aria-label")||node.getAttribute?.("title")||"").replace(/\s*\([^)]*\)\s*$/," ").trim().toLowerCase();
    if((action==="next"?/^(next(?: song| track)?|skip (?:forward|next))$/:/^(previous(?: song| track)?|skip (?:back|backward|previous))$/).test(label))return true;
    const icon=String(node.getAttribute?.("icon")||node.getAttribute?.("data-icon")||"");
    return (action==="next"?/skip[-_]next(?:$|\W)/:/skip[-_]previous(?:$|\W)/).test(icon);
  }
  function findControl(config,action) {
    let unavailable=false;const seen=new Set();
    for(const root of all(document,config.root).slice(0,16))for(const scope of scopes(root)){
      const candidates=[...all(scope,config[action]),...all(scope,'[aria-label],[title],yt-icon[icon],[data-icon]').filter(node=>semanticAction(node,action))];
      for(const candidate of candidates)for(const button of actionable(candidate)){
        if(seen.has(button))continue;seen.add(button);
        if(!visible(button))continue;
        if(disabled(button)){unavailable=true;continue;}
        return{button,status:"available"};
      }
    }
    return{button:null,status:unavailable?"disabled":"missing"};
  }
  function changed(before,after) {
    if(!after||after.connected===false||after.isAdvertisement)return false;
    if(before.mediaId&&after.mediaId&&before.mediaId!==after.mediaId)return true;
    if(after.title&&after.artist&&(before.title!==after.title||before.artist!==after.artist))return true;
    // Previous commonly restarts the current song. Repeat-one can do the same
    // for Next; a real backward clock reset is observable without inventing IDs.
    return Number.isFinite(before.position)&&Number.isFinite(after.position)&&before.position>=1&&after.position<=2&&before.position-after.position>=.75;
  }
  function create(session) {
    const handlers=new Map();
    try{
      const original=session?.setActionHandler;
      if(typeof original==="function")session.setActionHandler=function(name,callback){
        const result=Reflect.apply(original,this,arguments);
        if(ACTIONS.has(name)){if(typeof callback==="function")handlers.set(name,callback);else handlers.delete(name);}
        return result;
      };
    }catch{/* Public scoped DOM remains available if a page protects its API. */}
    async function call(name,detail={}){const handler=handlers.get(name);if(!handler)return false;await handler({action:name,...detail});return true;}
    async function skip(action,config,readState) {
      const before={...readState()},control=findControl(config,action);
      if(control.status==="disabled")throw Error(action==="previous"?"Previous track is unavailable in this player":"Next track is unavailable in this player");
      const handler=handlers.get(action==="next"?"nexttrack":"previoustrack");
      let failure=null,notify=()=>{};
      if(handler){try{Promise.resolve(handler({action:action==="next"?"nexttrack":"previoustrack"})).then(()=>notify(),error=>{failure=error;notify();});}catch(error){failure=error;}}
      else if(control.button)control.button.click();
      else throw Error("Playback button unavailable. Refresh the music tab and check its player controls.");
      // A page action is not proof of success. Observe the scoped player and
      // media events; unlike repeated timer polling these stay responsive in a
      // background tab. One finite deadline covers an unconfirmed action.
      if(changed(before,readState()))return{path:handler?"media-session":"player-button"};
      if(failure)throw Error(String(failure.message||"Player rejected playback control"));
      await new Promise((resolve,reject)=>{
        let finished=false,observer=null,timeout=null;
        const events=["loadedmetadata","durationchange","seeking","seeked","timeupdate","playing"];
        function finish(error){if(finished)return;finished=true;clearTimeout(timeout);observer?.disconnect();for(const name of events)document.removeEventListener?.(name,check,true);globalThis.removeEventListener?.("yt-navigate-finish",check);notify=()=>{};error?reject(error):resolve();}
        function check(){if(finished)return;try{if(changed(before,readState()))finish();else if(failure)finish(Error(String(failure.message||"Player rejected playback control")));}catch(error){finish(error);}}
        notify=check;
        for(const name of events)document.addEventListener?.(name,check,true);
        globalThis.addEventListener?.("yt-navigate-finish",check);
        if(typeof MutationObserver==="function"){
          observer=new MutationObserver(check);
          for(const root of all(document,config.root).slice(0,8))for(const scope of scopes(root))observer.observe(scope,{subtree:true,childList:true,characterData:true,attributes:true,attributeFilter:["title","aria-label","href"]});
        }
        timeout=setTimeout(()=>{check();if(!finished)finish(Error("Playback control was sent, but the player did not confirm a track change. It was not repeated."));},1100);
        check();
      });
      return{path:handler?"media-session":"player-button"};
    }
    return Object.freeze({call,skip,findControl:(config,action)=>findControl(config,action)});
  }
  globalThis.MacBeatsPageControls=Object.freeze({create,findControl});
})();
