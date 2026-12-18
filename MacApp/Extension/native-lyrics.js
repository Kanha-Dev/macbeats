// Reads YouTube Music's own normal web lyrics response. No mobile client,
// catalog substitution, inferred cue positions, or page text scraping is used.
(() => {
  "use strict";
  const MAX_LINES = 1200, MAX_BYTES = 58000;
  const clean = (value, limit = 2000) => typeof value === "string"
    ? value.replace(/[\u0000-\u0008\u000b-\u001f\u007f]/g, "").trim().slice(0, limit) : "";
  function find(root, predicate) {
    const queue = [root]; let visited = 0;
    while (visited < queue.length && visited < 30000) {
      const item = queue[visited++];
      if (!item || typeof item !== "object") continue;
      if (predicate(item)) return item;
      for (const value of Object.values(item)) if (value && typeof value === "object") queue.push(value);
    }
    return null;
  }
  const textOf = value => typeof value === "string" ? value : typeof value?.simpleText === "string" ? value.simpleText
    : Array.isArray(value?.runs) ? value.runs.map(run => typeof run.text === "string" ? run.text : "").join("") : "";
  const unavailable = () => ({status:"unavailable",source:"YouTube Music",lines:[],plainLines:[]});
  const sourceText = value => clean(value,256).replace(/\s+/g," ");
  function bounded(result) {return new TextEncoder().encode(JSON.stringify(result)).length <= MAX_BYTES ? result : unavailable();}
  function plainResult(text, attribution) {
    // Keep original script, punctuation, spacing and blank stanza lines.
    const plainLines = text.replace(/\r\n?/g,"\n").split("\n");
    if (!plainLines.some(line=>line.trim()) || plainLines.length > MAX_LINES
        || plainLines.some(line=>line.length>2000 || /[\u0000-\u0008\u000b-\u001f\u007f]/.test(line))) return unavailable();
    return bounded({status:"untimed",source:"YouTube Music",lines:[],plainLines,
      ...(attribution ? {attribution:sourceText(attribution)} : {})});
  }
  function parse(response) {
    const timed = find(response, item => Array.isArray(item.timedLyricsData));
    if (timed) {
      const raw = timed.timedLyricsData, attribution = textOf(timed.sourceMessage);
      if (!raw.length || raw.length > MAX_LINES || raw.some(cue=>typeof cue.lyricLine!=="string")) return unavailable();
      const asPlain=()=>plainResult(raw.map(cue=>cue.lyricLine).join("\n"),attribution);
      const lines = []; let previous = -1;
      for (const cue of raw) {
        if (cue.lyricLine.length>2000) return asPlain();
        const text = clean(cue.lyricLine);
        const numeric = value => typeof value === "number" || (typeof value === "string" && /^\d+$/.test(value));
        const start = Number(cue.cueRange?.startTimeMilliseconds), end = Number(cue.cueRange?.endTimeMilliseconds);
        if (!cue.cueRange || !numeric(cue.cueRange.startTimeMilliseconds) || !numeric(cue.cueRange.endTimeMilliseconds)
            || !Number.isSafeInteger(start) || !Number.isSafeInteger(end) || start < previous
            || start < 0 || end <= start || end > 86400000) return asPlain();
        previous = start;
        if (text) lines.push({text, startMilliseconds: start, endMilliseconds: end});
      }
      return bounded({status:lines.length?"timed":"unavailable",source:"YouTube Music",lines,plainLines:[],
        ...(attribution?{attribution:sourceText(attribution)}:{})});
    }
    const shelf = find(response, item => item.musicDescriptionShelfRenderer?.description)?.musicDescriptionShelfRenderer;
    return shelf ? plainResult(textOf(shelf.description),textOf(shelf.footer)||textOf(shelf.sourceMessage)||textOf(shelf)) : unavailable();
  }
  async function revision(value) {
    const data = new TextEncoder().encode(JSON.stringify(value));
    if (globalThis.crypto?.subtle) {
      const hash = await crypto.subtle.digest("SHA-256", data);
      return Array.from(new Uint8Array(hash), byte => byte.toString(16).padStart(2, "0")).join("");
    }
    let hash = 2166136261;
    for (const byte of data) hash = Math.imul(hash ^ byte, 16777619);
    return (hash >>> 0).toString(16);
  }
  async function load(videoId, signal, onBrowse = () => {}) {
    const config = globalThis.ytcfg;
    const original = config?.get?.("INNERTUBE_CONTEXT");
    if (!original?.client || !/^WEB(?:_REMIX)?$/.test(original.client.clientName)) return null;
    const context = JSON.parse(JSON.stringify(original));
    const key = config.get("INNERTUBE_API_KEY");
    const headers = {"Content-Type": "application/json"};
    const clientName = config.get("INNERTUBE_CONTEXT_CLIENT_NAME");
    const version = context.client.clientVersion;
    if (clientName) headers["X-YouTube-Client-Name"] = String(clientName);
    if (version) headers["X-YouTube-Client-Version"] = String(version);
    async function request(endpoint, body) {
      const url = new URL(`/youtubei/v1/${endpoint}`, location.origin);
      url.searchParams.set("prettyPrint", "false");
      if (typeof key === "string") url.searchParams.set("key", key);
      const response = await fetch(url.href, {method: "POST", credentials: "same-origin", headers,
        body: JSON.stringify({context, ...body}), signal});
      if (!response.ok) throw new Error("Native lyrics unavailable");
      const text = await response.text();
      if (text.length > 4000000) throw new Error("Native response too large");
      return JSON.parse(text);
    }
    let next;
    try {next = await request("next", {videoId});}
    catch(error){if(signal.aborted)throw error;return fromNativeDOM(null,videoId)||unavailable();}
    const endpoint = find(next, item => typeof item.browseEndpoint?.browseId === "string"
      && item.browseEndpoint.browseId.startsWith("MPLYt"))?.browseEndpoint;
    if (!endpoint) return fromNativeDOM(null,videoId)||unavailable();
    onBrowse(endpoint.browseId);
    try {
      const parsed=parse(await request("browse", {browseId: endpoint.browseId,
        ...(typeof endpoint.params === "string" ? {params: endpoint.params} : {})}));
      // A loaded native Lyrics renderer can carry real cues even when the
      // ordinary WEB_REMIX browse response supplies only a description shelf.
      // Prefer those actual cues only under the same exact renderer binding.
      const rendered=fromNativeDOM(endpoint.browseId,videoId);
      return rendered?.status==="timed" ? rendered : parsed.status!=="unavailable" ? parsed : rendered||parsed;
    } catch(error) {if(signal.aborted)throw error;return fromNativeDOM(endpoint.browseId,videoId)||unavailable();}
  }
  function fromNativeDOM(browseId,videoId) {
    if(typeof document==="undefined")return null;
    const current=document.querySelector("#movie_player")?.getVideoData?.()?.video_id;
    if(current!==videoId)return null;
    const renderer=document.querySelector('ytmusic-tab-renderer[page-type="MUSIC_PAGE_TYPE_TRACK_LYRICS"], #tab-renderer[page-type="MUSIC_PAGE_TYPE_TRACK_LYRICS"]');
    const data=renderer?.data;
    // A visible Lyrics tab alone does not prove its content belongs to this
    // recording. Require its data to carry the exact next-response browse ID.
    const exactBrowse=browseId&&find(data,item=>item.browseId===browseId||item.browseEndpoint?.browseId===browseId);
    const exactVideo=find(data,item=>item.videoId===videoId||item.video_id===videoId);
    if(!data||(!exactBrowse&&!exactVideo))return null;
    const result=parse(data);return result.status!=="unavailable"?result:null;
  }
  function createObserver(publish) {
    let current = null, identity = null, controller = null, generation = 0, attempted = false;
    let browseId=null,lastStatus=null,lastRevision=null,lastDOMCheck=-Infinity,domChecks=0;
    async function emit(result, token) {
      if(token!==generation||!current?.connected||current.isAdvertisement||!result)return;
      const hash=await revision(result);
      if(token!==generation||!current?.connected||current.isAdvertisement
          ||(lastStatus==="timed"&&result.status!=="timed")||hash===lastRevision)return;
      lastStatus=result.status;lastRevision=hash;
      publish({protocolVersion:1,mediaId:current.mediaId,documentID:current.documentID,
        sourceSequence:current.sequence,capturedAt:Date.now()/1000,revision:hash,...result});
    }
    return snapshot => {
      current = snapshot;
      const eligible = snapshot.connected && !snapshot.isAdvertisement && typeof snapshot.mediaId === "string" && snapshot.mediaId;
      const key = eligible ? `${snapshot.documentID}|${snapshot.mediaId}` : null;
      if (key !== identity) {
        identity=key;controller?.abort();controller=null;generation++;attempted=false;
        browseId=null;lastStatus=null;lastRevision=null;lastDOMCheck=-Infinity;domChecks=0;
      }
      if(!key)return;
      if(attempted){
        // Native rendering can arrive after the first browse request. At most
        // 90 DOM-only checks per track, two seconds apart, can promote real
        // bound cues. Heartbeats never launch repeated network lyric requests.
        const now=Date.now()/1000;
        if(lastStatus!=="timed"&&domChecks<90&&now-lastDOMCheck>=2){
          lastDOMCheck=now;domChecks++;
          const rendered=fromNativeDOM(browseId,snapshot.mediaId);
          if(rendered?.status==="timed")void emit(rendered,generation).catch(()=>{});
        }
        return;
      }
      if (!globalThis.ytcfg?.get?.("INNERTUBE_CONTEXT")) return;
      attempted = true;
      const token = generation;
      controller = new AbortController();
      const requestController = controller;
      const timeout = setTimeout(() => requestController.abort(), 12000);
      void load(snapshot.mediaId, requestController.signal, value=>{if(token===generation)browseId=value;})
        .catch(() => ({status: "unavailable", source: "YouTube Music", lines: []}))
        .then(async result => {
          if (token !== generation) return;
          if (!result) { attempted = false; return; }
          await emit(result,token);
        }).catch(() => {}).finally(() => clearTimeout(timeout));
    };
  }
  globalThis.MacBeatsNativeYouTubeLyrics = Object.freeze({parse, plainResult, fromNativeDOM, load, createObserver});
})();
