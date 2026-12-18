(() => {
  "use strict";
  if (window.__verciCloneProbeV1) return;
  window.__verciCloneProbeV1 = true;
  const CHANNEL = "verciclone-playback-v1";
  const EVENTS = ["play", "playing", "pause", "seeking", "seeked", "ratechange", "durationchange", "loadedmetadata", "emptied", "ended", "waiting", "stalled", "canplay"];
  let media = null;
  let sequence = 0;
  let waiting = false;
  let clockRevision = 0;
  let previousSample = null;
  let progressAnchor = null;
  let observedBar = null, observedPlayer = null;
  let barObserver = null, playerObserver = null;
  let metadataScheduled = false;
  let lastMetadataEmit = -Infinity;
  let observedAdvertisement = false;
  const documentID = globalThis.crypto?.randomUUID?.() || `${Date.now()}-${Math.random().toString(36).slice(2)}`;
  const commandResults = new Map(), inFlightCommands = new Map();
  const pageControls=globalThis.MacBeatsPageControls?.create(navigator.mediaSession);
  const controlConfig={root:"ytmusic-player-bar",next:'.next-button,#next-button,[data-testid="next-button"],[data-action="next"],[aria-keyshortcuts*="Shift+N"]',previous:'.previous-button,#previous-button,[data-testid="previous-button"],[data-action="previous"],[aria-keyshortcuts*="Shift+P"]'};
  const observeNativeLyrics = globalThis.MacBeatsNativeYouTubeLyrics?.createObserver(payload => {
    window.postMessage({channel: CHANNEL, nativeLyrics: payload}, location.origin);
  });
  const nodeText = selectors => {
    for (const selector of selectors) {
      const value = document.querySelector(selector)?.textContent?.trim();
      if (value) return value;
    }
    return "";
  };

  function findMedia() {
    // YTM uses an HTMLVideoElement for both audio-only and video playback.
    return document.querySelector("ytmusic-player video") ?? document.querySelector("#movie_player video") ?? document.querySelector("video, audio");
  }

  function scheduleMetadataSample() {
    if (metadataScheduled) return;
    metadataScheduled = true;
    // A track change can replace several related nodes in one render pass.
    // Coalesce them before reading a single coherent metadata snapshot.
    const delay = Math.max(16, 100 - (performance.now() - lastMetadataEmit));
    setTimeout(() => {
      metadataScheduled = false;
      lastMetadataEmit = performance.now();
      emit("metadata");
    }, delay);
  }

  function relevantMetadataNode(node) {
    const element = node?.nodeType === 3 ? node.parentElement : node;
    return !!(element?.matches?.(".title, .byline, .subtitle, img")
      || element?.closest?.(".title, .byline, .subtitle, img")
      || element?.querySelector?.(".title, .byline, .subtitle, img"));
  }

  function observeMetadata() {
    if (typeof MutationObserver === "undefined") return;
    const bar = document.querySelector("ytmusic-player-bar");
    const player = document.querySelector("#movie_player");
    if (bar !== observedBar) {
      barObserver?.disconnect();
      observedBar = bar;
      if (bar) {
        barObserver = new MutationObserver(records => {
          // Ignore elapsed-time/progress text and animated button classes.
          if (records.some(record => relevantMetadataNode(record.target)
              || [...record.addedNodes, ...record.removedNodes].some(relevantMetadataNode))) scheduleMetadataSample();
        });
        barObserver.observe(bar, {subtree: true, childList: true, characterData: true,
          attributes: true, attributeFilter: ["src", "srcset", "title"]});
      }
    }
    if (player !== observedPlayer) {
      playerObserver?.disconnect();
      observedPlayer = player;
      if (player) {
        observedAdvertisement = player.classList.contains("ad-showing") || player.classList.contains("ad-interrupting");
        playerObserver = new MutationObserver(() => {
          const advertisement = player.classList.contains("ad-showing") || player.classList.contains("ad-interrupting");
          if (advertisement !== observedAdvertisement) {
            observedAdvertisement = advertisement;
            scheduleMetadataSample();
          }
        });
        playerObserver.observe(player, {attributes: true, attributeFilter: ["class"]});
      }
    }
  }

  function readSnapshot(event) {
    const session = navigator.mediaSession?.metadata;
    const title = nodeText(["ytmusic-player-bar .title.ytmusic-player-bar", "ytmusic-player-bar yt-formatted-string.title", "ytmusic-player-bar .title"])
      || session?.title || "";
    const artist = nodeText(["ytmusic-player-bar .byline a", "ytmusic-player-bar .subtitle a", "ytmusic-player-bar .byline"])
      || session?.artist || "";
    const image = document.querySelector("ytmusic-player-bar img.image, ytmusic-player-bar img");
    const artwork = session?.artwork;
    const artworkURL = artwork?.length ? artwork[artwork.length - 1].src : image?.currentSrc || image?.src || null;
    const player = document.querySelector("#movie_player");
    let mediaId = new URL(location.href).searchParams.get("v");
    // The current watch URL may still point to the preceding track during an
    // automatic queue transition. Prefer the embedded player's current ID.
    try {
      const data = player?.getVideoData?.();
      if (typeof data?.video_id === "string" && data.video_id) mediaId = data.video_id;
    } catch { /* DOM metadata remains a usable fallback. */ }
    const position = media?.currentTime || 0;
    const sampleMonotonic = performance.now() / 1000;
    const sampledAt = Date.now() / 1000;
    const paused = !media || media.paused || media.ended;
    const isAdvertisement = !!player?.classList.contains("ad-showing") || !!player?.classList.contains("ad-interrupting");
    const playbackRate = media?.playbackRate || 1;
    const ready = !!media && media.readyState >= HTMLMediaElement.HAVE_FUTURE_DATA;
    let clockStalled = false;
    if (!media || paused || media.seeking || isAdvertisement) {
      progressAnchor = null;
    } else if (!progressAnchor || Math.abs(position - progressAnchor.position) > 0.004) {
      if (progressAnchor && ready && position > progressAnchor.position + 0.004) waiting = false;
      progressAnchor = {position, sampleMonotonic};
    } else {
      // Some player stalls do not emit waiting and retain readyState=4. A
      // fresh heartbeat must not repeatedly extrapolate a frozen media clock.
      clockStalled = sampleMonotonic - progressAnchor.sampleMonotonic >= 0.35;
    }
    if (previousSample) {
      const expected = previousSample.position + (previousSample.paused || previousSample.buffering ? 0 : Math.max(0, sampleMonotonic - previousSample.sampleMonotonic) * previousSample.playbackRate);
      if (mediaId !== previousSample.mediaId || isAdvertisement !== previousSample.isAdvertisement
          || Math.abs(position - expected) > 0.35) clockRevision++;
    }
    if (event === "seeking" || event === "seeked") clockRevision++;
    const snapshot = {
      source: "youtube-music-chrome",
      mediaId,
      title,
      artist: artist.replace(/\s*[•·]\s*$/, ""),
      album: session?.album || null,
      artworkURL,
      pageURL: location.href,
      duration: Number.isFinite(media?.duration) ? media.duration : null,
      position,
      playbackRate,
      paused,
      buffering: !!media && !media.paused && (waiting || media.seeking || !ready || clockStalled),
      isAdvertisement,
      observedAt: sampledAt,
      sampledAt,
      sampleMonotonic,
      documentID,
      clockRevision,
      sequence: ++sequence,
      event,
      connected: event !== "pagehide"
    };
    previousSample = snapshot;
    return snapshot;
  }

  function emit(event = "heartbeat") {
    const next = findMedia();
    if (next !== media) {
      if (media) for (const name of EVENTS) media.removeEventListener(name, onMediaEvent);
      media = next;
      waiting = false;
      clockRevision++;
      previousSample = null;
      progressAnchor = null;
      if (media) for (const name of EVENTS) media.addEventListener(name, onMediaEvent, {passive: true});
    }
    observeMetadata();
    const snapshot = readSnapshot(event);
    window.postMessage({channel: CHANNEL, snapshot}, location.origin);
    observeNativeLyrics?.(snapshot);
  }

  function onMediaEvent(event) {
    if (event.type === "waiting" || (event.type === "stalled" && media?.readyState < HTMLMediaElement.HAVE_FUTURE_DATA)) waiting = true;
    if (["playing", "canplay", "seeked", "pause", "ended"].includes(event.type)) waiting = false;
    emit(event.type);
  }

  async function performCommand(command) {
    if (!command || typeof command.id !== "string" || !command.id || command.id.length > 128) return null;
    if (commandResults.has(command.id)) return commandResults.get(command.id);
    const result = {id: command.id, ok: false};
    const age = Date.now() / 1000 - command.createdAt;
    const current = readSnapshot("command-check");
    const identity = current.mediaId || `${current.title}\u001f${current.artist}`;
    if (!Number.isFinite(age) || age < -1 || age > 3) result.error = "Playback command expired";
    else if (!current.connected || current.isAdvertisement || !media) result.error = "No controllable music is playing";
    else if ((!command.mediaId && !command.trackIdentifier)
      || (command.mediaId && command.mediaId !== current.mediaId)
      || (command.trackIdentifier && command.trackIdentifier !== identity)) result.error = "The current track changed";
    else {
      try {
        switch (command.action) {
          case "playPause":
            if (media.paused) await media.play(); else media.pause();
            break;
          case "seekOffset":
          case "seekTo": {
            if (!Number.isFinite(command.value) || (command.action === "seekOffset" && Math.abs(command.value) > 3600)
                || (command.action === "seekTo" && (command.value < 0 || command.value > 86400))) throw new Error("Invalid seek position");
            let target = command.action === "seekOffset" ? media.currentTime + command.value : command.value;
            target = Math.max(0, Number.isFinite(media.duration) ? Math.min(target, media.duration) : target);
            media.currentTime = target;
            clockRevision++;
            break;
          }
          case "next":
          case "previous": {
            if(!pageControls)throw Error("Refresh the music tab to connect playback controls");
            await pageControls.skip(command.action,controlConfig,()=>readSnapshot("command-confirm"));
            break;
          }
          default: throw new Error("Unsupported playback command");
        }
        result.ok = true;
        emit("command");
      } catch (error) { result.error = String(error.message || "Playback command failed").slice(0, 256); }
    }
    commandResults.set(command.id, result);
    if (commandResults.size > 64) commandResults.delete(commandResults.keys().next().value);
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
    if (event.source !== window || event.origin !== "https://music.youtube.com" || event.data?.channel !== "verciclone-command-v1") return;
    void executeCommand(event.data.command).then(commandResult => {
      if (commandResult) window.postMessage({channel: CHANNEL, commandResult}, location.origin);
    });
  });

  window.addEventListener("yt-navigate-finish", () => emit("navigation"), {passive: true});
  document.addEventListener("visibilitychange", () => emit("visibility"), {passive: true});
  window.addEventListener("pagehide", () => emit("pagehide"), {passive: true});
  // The clock itself is read from the media element; no time is inferred from
  // a CSS progress bar or from elapsed wall time inside the extension.
  setInterval(() => emit(), 500);
  emit("initial");
})();
