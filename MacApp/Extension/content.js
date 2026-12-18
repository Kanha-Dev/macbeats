(() => {
  "use strict";
  const supportedOrigins = new Set(["https://music.youtube.com", "https://open.spotify.com", "https://music.apple.com"]);
  if (!supportedOrigins.has(location.origin)) return;
  let invalidated = false;
  const pendingCommands = new Map();
  window.addEventListener("message", event => {
    if (invalidated || event.source !== window || event.origin !== location.origin || event.data?.channel !== "verciclone-playback-v1") return;
    if (event.data.commandResult && typeof event.data.commandResult.id === "string") {
      const result = event.data.commandResult;
      const pending = pendingCommands.get(result.id);
      if (pending) {
        clearTimeout(pending.timeout);
        pendingCommands.delete(result.id);
        for(const reply of pending.replies)reply(result);
      }
      return;
    }
    if (location.origin === "https://music.youtube.com" && event.data.nativeLyrics && typeof event.data.nativeLyrics === "object") {
      try { chrome.runtime.sendMessage({type: "nativeYouTubeLyrics", payload: event.data.nativeLyrics}).catch(() => {}); }
      catch { invalidated = true; }
      return;
    }
    const snapshot = event.data.snapshot;
    if (!snapshot || typeof snapshot !== "object") return;
    globalThis.macBeatsLyricsPanel?.updatePlayback(snapshot);
    // The worker validates and allowlists every field again before native I/O.
    try {
      chrome.runtime.sendMessage({type: "playback", snapshot}).catch(() => {});
    } catch { invalidated = true; }
  });
  chrome.runtime.onMessage.addListener((message, sender, reply) => {
    if (sender.id !== chrome.runtime.id) return false;
    if (message?.type === "lyricsPublication") {
      const accepted = globalThis.macBeatsLyricsPanel?.updatePublication(message.publication) === true;
      reply({ok: accepted, ...(accepted ? {revision: message.publication.revision, mode: message.publication.mode} : {})});
      return false;
    }
    if (message?.type !== "command" || typeof message.command?.id !== "string") return false;
    const command = message.command;
    const existing=pendingCommands.get(command.id);
    if(existing){if(existing.replies.length<8)existing.replies.push(reply);else reply({id:command.id,ok:false,delivered:false,error:"Playback controls are busy"});return true;}
    const replies=[reply];
    const timeout = setTimeout(() => {
      pendingCommands.delete(command.id);
      for(const respond of replies)respond({id: command.id, ok: false, delivered: false, error: "Playback control timed out"});
    }, 2000);
    pendingCommands.set(command.id, {replies, timeout});
    window.postMessage({channel: "verciclone-command-v1", command}, location.origin);
    return true;
  });
})();
