// Public browser/player adapter for Spotify and Apple Music web. No private
// stores, authenticated endpoints, audio downloads or credential access.
(() => {
  "use strict";
  const providers = {
    "https://open.spotify.com": {source: "spotify-chrome", prefix: "spotify", title: ['[data-testid="context-item-info-title"]'], artist: ['[data-testid="context-item-info-artist"]'], root: '[data-testid="now-playing-widget"], footer', link: 'a[href*="/track/"]', next: '[data-testid="control-button-skip-forward"]', previous: '[data-testid="control-button-skip-back"]', play: '[data-testid="control-button-playpause"]', ad: '[data-testid="now-playing-bar"] [data-testid="ad-slot"], [data-testid="now-playing-widget"] [data-testid="ad-badge"]'},
    "https://music.apple.com": {source: "apple-music-chrome", prefix: "apple-music", title: ['amp-chrome-player .lcd-meta__primary', '.web-chrome-playback-lcd__song-name'], artist: ['amp-chrome-player .lcd-meta__secondary', '.web-chrome-playback-lcd__sub-copy'], root: 'amp-chrome-player, .web-chrome-playback-lcd', link: 'a[href*="/song/"], a[href*="?i="], a[href*="&i="]', next: 'amp-chrome-player [data-testid="next-button"], .web-chrome-playback-controls__next', previous: 'amp-chrome-player [data-testid="previous-button"], .web-chrome-playback-controls__previous', play: 'amp-chrome-player [data-testid="play-pause-button"], .web-chrome-playback-controls__playback-btn', ad: 'amp-chrome-player [data-testid="advertisement"]'}
  };
  const provider = providers[location.origin];
  if (!provider || window.__macBeatsWebProbeV1) return;
  window.__macBeatsWebProbeV1 = true;
  const CHANNEL = "verciclone-playback-v1";
  const EVENTS = ["play", "playing", "pause", "seeking", "seeked", "ratechange", "durationchange", "loadedmetadata", "emptied", "ended", "waiting", "stalled", "canplay"];
  const documentID = globalThis.crypto?.randomUUID?.() || `${Date.now()}-${Math.random().toString(36).slice(2)}`;
  const commandResults = new Map(), inFlightCommands = new Map();
  const pageControls=globalThis.MacBeatsPageControls?.create(navigator.mediaSession);
  const controlConfig={...provider,next:provider.next.replaceAll("amp-chrome-player ",""),previous:provider.previous.replaceAll("amp-chrome-player ",""),root:provider.prefix==="apple-music"?"amp-chrome-player,.web-chrome-playback-controls,.web-chrome-playback-lcd":provider.root};
  const capturedMedia = [];
  let media = null, waiting = false, sequence = 0, clockRevision = 0, previousSample = null, progressAnchor = null;
  let positionState = null, lastSessionKey = "", scheduled = false, lastSessionPlaying = false;
  const session = navigator.mediaSession;
  const finite = value => typeof value === "number" && Number.isFinite(value);
  const bounded = value => typeof value === "string" ? value.trim().slice(0,512) : "";
  const metadataKey = () => `${bounded(session?.metadata?.title)}\u001f${bounded(session?.metadata?.artist)}\u001f${bounded(session?.metadata?.album)}`;
  const text = selectors => {
    for (const selector of selectors) { const value = bounded(document.querySelector(selector)?.textContent); if (value) return value; }
    return "";
  };
  // Retain only a few weak media references: some DRM players keep their audio
  // element off-DOM. Public play() is observed without changing its return.
  function rememberMedia(element) {
    if (!element || capturedMedia.some(ref => ref.deref() === element)) return;
    if (typeof WeakRef === "function") { capturedMedia.push(new WeakRef(element)); if (capturedMedia.length > 8) capturedMedia.shift(); }
  }
  try {
    const original = HTMLMediaElement.prototype.play;
    HTMLMediaElement.prototype.play = function(...args) { rememberMedia(this); return Reflect.apply(original, this, args); };
  } catch { /* A hardened page may reject hooks; DOM media remains supported. */ }
  // Capture the standard API that browsers themselves use for system media
  // controls. Only fresh position states are eligible, bound to metadata.
  if (session) {
    try {
      const original = session.setPositionState;
      if (typeof original === "function") session.setPositionState = function(state) {
        const result = Reflect.apply(original, this, arguments); // preserve native validation
        positionState = state && finite(state.duration) && state.duration > 0 && finite(state.position ?? 0)
          && (state.position ?? 0) >= 0 && (state.position ?? 0) <= state.duration && finite(state.playbackRate ?? 1) && (state.playbackRate ?? 1) > 0
          ? {duration: state.duration, position: state.position ?? 0, playbackRate: state.playbackRate ?? 1, at: performance.now()/1000, updatedAt: performance.now()/1000, key: metadataKey()} : null;
        schedule(); return result;
      };
    } catch { /* Normal player controls remain available. */ }
  }
  function findMedia() {
    const nodes = [...[...(document.querySelectorAll?.("audio, video") || [])].slice(0,128), ...capturedMedia.map(ref => ref.deref()).filter(Boolean)];
    // An idle sound-effect element must not replace a playing song element.
    const valid = [...new Set(nodes)].filter(node => finite(node.currentTime) && finite(node.duration) && node.duration > 0);
    const clock = positionState?.key === metadataKey() && performance.now()/1000 - positionState.updatedAt <= 4 ? positionState : null;
    // A public song duration proves that a 30-second preview/sound-effect is
    // not the song clock. Never combine one element's clock with another
    // player's MediaSession metadata.
    const matching = clock ? valid.filter(node => Math.abs(node.duration-clock.duration) <= 1) : valid;
    const playing = matching.filter(node => !node.paused && !node.ended);
    if (playing.length > 1) return null;
    return playing[0] || matching.find(node => node === media) || (matching.length === 1 ? matching[0] : null);
  }
  function trackID(title, artist, duration) {
    const root = document.querySelector(provider.root);
    const link = root?.querySelector?.(provider.link);
    let url;
    try { url = new URL(link?.href || link?.getAttribute?.("href"), location.origin); } catch { /* metadata-bound fallback */ }
    const normalizedTitle = title.trim().normalize("NFKC").toLocaleLowerCase();
    const linkTitle = link?.textContent?.trim() || link?.getAttribute?.("title")?.trim() || text(provider.title);
    const linkMatches = !!linkTitle && linkTitle.normalize("NFKC").toLocaleLowerCase() === normalizedTitle;
    // A queue navigation URL can lag behind MediaSession metadata. Use a
    // provider ID only when the scoped now-playing title agrees; otherwise
    // bind the identity to current metadata instead of reusing the old song.
    if (url?.origin === location.origin && linkMatches) {
      const match = provider.prefix === "spotify" ? url.pathname.match(/\/track\/([A-Za-z0-9]{1,64})(?:\/|$)/) : url.pathname.match(/^(?:\/[a-z]{2})?\/song\/(?:[^/]+\/)?([0-9]+)\/?$/);
      const id = (provider.prefix === "apple-music" ? url.searchParams.get("i") : null) || match?.[1];
      if (id && (provider.prefix === "spotify" || /^[0-9]{1,32}$/.test(id))) return `${provider.prefix}:${provider.prefix === "spotify" ? "track" : "song"}:${id}`;
    }
    if (!title || !artist) return null;
    let hash = 2166136261;
    for (const character of `${title}\u001f${artist}\u001f${Math.round(duration || 0)}`) hash = Math.imul(hash ^ character.codePointAt(0), 16777619);
    return `${provider.prefix}:metadata:${(hash >>> 0).toString(16).padStart(8, "0")}`;
  }
  function readSnapshot(event) {
    const sampleMonotonic = performance.now()/1000, sampledAt = Date.now()/1000;
    const title = bounded(session?.metadata?.title) || text(provider.title);
    const artist = bounded(session?.metadata?.artist) || text(provider.artist);
    const key = metadataKey();
    if (key !== lastSessionKey) { if (positionState?.key !== key) positionState = null; lastSessionKey = key; clockRevision++; }
    const sessionPlaying = session?.playbackState === "playing";
    if (positionState && sessionPlaying !== lastSessionPlaying) {
      if (lastSessionPlaying) positionState.position = Math.min(positionState.duration, positionState.position + Math.max(0,sampleMonotonic-positionState.at)*positionState.playbackRate);
      positionState.at = sampleMonotonic;
    }
    lastSessionPlaying = sessionPlaying;
    const state = positionState?.key === key && sampleMonotonic - positionState.updatedAt <= 4 ? positionState : null;
    const trustworthy = !!media || !!state;
    const duration = media?.duration ?? state?.duration ?? null;
    const paused = !title || !artist || !trustworthy || (media ? media.paused || media.ended || session?.playbackState === "paused" : !sessionPlaying);
    const playbackRate = media?.playbackRate || state?.playbackRate || 1;
    const position = media ? media.currentTime : state ? Math.min(state.duration, state.position + (paused ? 0 : Math.max(0, sampleMonotonic-state.at)*state.playbackRate)) : 0;
    const artwork = session?.metadata?.artwork;
    const image = document.querySelector(provider.root)?.querySelector?.("img");
    const artworkURL = artwork?.length ? artwork[artwork.length-1].src : image?.currentSrc || image?.src || null;
    const isAdvertisement = !!document.querySelector(provider.ad) || /^(advertisement|advertising|spotify ad)$/i.test(title);
    const ready = media ? media.readyState >= HTMLMediaElement.HAVE_FUTURE_DATA : !!state;
    let clockStalled = false;
    if (!media || paused || media.seeking || isAdvertisement) progressAnchor = null;
    else if (!progressAnchor || Math.abs(position-progressAnchor.position) > .004) {
      if (progressAnchor && ready && position > progressAnchor.position + .004) waiting = false;
      progressAnchor = {position, at: sampleMonotonic};
    } else clockStalled = sampleMonotonic-progressAnchor.at >= .35;
    const mediaId = trackID(title, artist, duration);
    if (previousSample) {
      const expected = previousSample.position + (previousSample.paused || previousSample.buffering ? 0 : Math.max(0,sampleMonotonic-previousSample.sampleMonotonic)*previousSample.playbackRate);
      if (mediaId !== previousSample.mediaId || isAdvertisement !== previousSample.isAdvertisement || Math.abs(position-expected) > .35) clockRevision++;
    }
    if (["seeking", "seeked"].includes(event)) clockRevision++;
    return previousSample = {source: provider.source, mediaId, title, artist, album: session?.metadata?.album || null, artworkURL,
      pageURL: location.href, duration: finite(duration) ? duration : null, position: finite(position) ? position : 0,
      playbackRate, paused: !!paused, buffering: !paused && (!ready || waiting || media?.seeking || clockStalled), isAdvertisement,
      sampledAt, observedAt: sampledAt, sampleMonotonic, documentID, clockRevision, sequence: ++sequence, event, connected: event !== "pagehide"};
  }
  function emit(event = "heartbeat") {
    const next = findMedia();
    if (next !== media) {
      if (media) for (const name of EVENTS) media.removeEventListener?.(name, onMediaEvent);
      media = next; waiting = false; progressAnchor = null; previousSample = null; clockRevision++;
      if (media) for (const name of EVENTS) media.addEventListener?.(name, onMediaEvent, {passive: true});
    }
    window.postMessage({channel: CHANNEL, snapshot: readSnapshot(event)}, location.origin);
  }
  function schedule() { if (!scheduled) { scheduled = true; setTimeout(() => { scheduled = false; emit("metadata"); }, 50); } }
  function onMediaEvent(event) {
    if (event.type === "waiting" || event.type === "stalled" && media?.readyState < HTMLMediaElement.HAVE_FUTURE_DATA) waiting = true;
    if (["playing", "canplay", "seeked", "pause", "ended"].includes(event.type)) waiting = false;
    emit(event.type);
  }
  const enabledButton = selector => { const button = document.querySelector(selector); return button && !button.disabled && button.getAttribute("aria-disabled") !== "true" ? button : null; };
  async function action(name, detail = {}) {
    return pageControls ? pageControls.call(name,detail) : false;
  }
  async function performCommand(command) {
    if (!command || typeof command.id !== "string" || !command.id || command.id.length > 128) return null;
    if (commandResults.has(command.id)) return commandResults.get(command.id);
    const result = {id: command.id, ok: false};
    const age = Date.now()/1000-command.createdAt, current = readSnapshot("command-check");
    const identity = current.mediaId || `${current.title}\u001f${current.artist}`;
    if (!finite(age) || age < -1 || age > 3) result.error = "Playback command expired";
    else if (!current.connected || current.isAdvertisement || !current.title || !current.artist || (!media && !positionState)) result.error = "No controllable music is playing";
    else if ((!command.mediaId && !command.trackIdentifier) || command.mediaId && command.mediaId !== current.mediaId || command.trackIdentifier && command.trackIdentifier !== identity) result.error = "The current track changed";
    else try {
      switch (command.action) {
        case "playPause":
          if (media) { if (media.paused) await media.play(); else media.pause(); }
          else if (!await action(current.paused ? "play" : "pause")) { const button = enabledButton(provider.play); if (!button) throw Error("Playback button unavailable"); button.click(); }
          break;
        case "seekTo": case "seekOffset": {
          if (!finite(command.value) || command.action === "seekOffset" && Math.abs(command.value) > 3600 || command.action === "seekTo" && (command.value < 0 || command.value > 86400)) throw Error("Invalid seek position");
          const target = Math.max(0, Math.min(current.duration || 86400, command.action === "seekOffset" ? current.position+command.value : command.value));
          if (media) media.currentTime = target;
          else if (!await action("seekto", {seekTime: target, fastSeek: false})) throw Error("This player does not expose seeking");
          clockRevision++; break;
        }
        case "next": case "previous":
          if(!pageControls)throw Error("Refresh the music tab to connect playback controls");
          await pageControls.skip(command.action,controlConfig,()=>readSnapshot("command-confirm"));
          break;
        default: throw Error("Unsupported playback command");
      }
      result.ok = true; emit("command");
    } catch (error) { result.error = String(error.message || "Playback command failed").slice(0,256); }
    commandResults.set(command.id,result); if (commandResults.size > 64) commandResults.delete(commandResults.keys().next().value);
    return result;
  }
  async function executeCommand(command) {
    if(!command||typeof command.id!=="string"||!command.id||command.id.length>128)return null;
    if(commandResults.has(command.id))return commandResults.get(command.id);
    if(inFlightCommands.has(command.id))return inFlightCommands.get(command.id);
    if(inFlightCommands.size>=8)return{id:command.id,ok:false,error:"Playback controls are busy"};
    const pending=performCommand(command);inFlightCommands.set(command.id,pending);
    try{return await pending;}finally{inFlightCommands.delete(command.id);}
  }
  window.addEventListener("message", event => {
    if (event.source !== window || event.origin !== location.origin || event.data?.channel !== "verciclone-command-v1") return;
    void executeCommand(event.data.command).then(commandResult => { if (commandResult) window.postMessage({channel: CHANNEL, commandResult}, location.origin); });
  });
  document.addEventListener("visibilitychange", () => emit("visibility"), {passive: true});
  window.addEventListener("pagehide", () => emit("pagehide"), {passive: true});
  setInterval(() => emit(), 500);
  emit("initial");
})();
