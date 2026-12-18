// Shared, dependency-free validation and tab arbitration. The native host only
// receives this fixed shape; page messages never become native commands.
export const HOST_NAME = "com.local.verciclone.bridge";
export const SOURCE = "youtube-music-chrome"; // legacy YouTube-only messages
export const WEB_SOURCES = Object.freeze({
  "https://music.youtube.com": {source: SOURCE, service: "youtubeMusic", artwork: ["googleusercontent.com", "ytimg.com", "ggpht.com"]},
  "https://open.spotify.com": {source: "spotify-chrome", service: "spotify", artwork: ["scdn.co", "spotifycdn.com", "spotifycdn.net"]},
  "https://music.apple.com": {source: "apple-music-chrome", service: "appleMusic", artwork: ["mzstatic.com", "apple.com"]}
});
export function webSourceForURL(value) {
  try { const url = new URL(value); return url.username || url.password ? null : WEB_SOURCES[url.origin] ?? null; }
  catch { return null; }
}
export function playbackPreference(value) {
  return ["automatic", "youtubeMusic", "youtube-music-chrome", "youtube-music-safari", "spotify", "spotify-app", "spotify-chrome", "spotify-safari", "appleMusic", "apple-music-app", "apple-music-chrome", "apple-music-safari"].includes(value) ? value : "automatic";
}
export const MAX_AGE_SECONDS = 5;
export const MAX_PAUSED_AGE_SECONDS = 90;

const text = (value, maximum = 512) => typeof value === "string"
  ? value.replace(/[\u0000-\u001f\u007f]/g, " ").trim().slice(0, maximum) : "";
const finite = (value, fallback = 0) => typeof value === "number" && Number.isFinite(value) ? value : fallback;

function safeURL(value, allowedHosts) {
  try {
    const url = new URL(value);
    if (url.protocol !== "https:" || url.username || url.password || !allowedHosts.some(host => url.hostname === host || url.hostname.endsWith(`.${host}`))) return null;
    return url.href.slice(0, 4096);
  } catch { return null; }
}

export function normalizeSnapshot(input, tabId, now = Date.now() / 1000) {
  if (!input || typeof input !== "object" || !Number.isInteger(tabId) || tabId < 0) return null;
  const sourceInfo = webSourceForURL(input.pageURL);
  if (!sourceInfo || (input.source !== undefined && input.source !== sourceInfo.source)
      || (input.source === undefined && sourceInfo.source !== SOURCE)) return null;
  const pageURL = new URL(input.pageURL).href.slice(0, 4096);
  const mediaId = text(input.mediaId, 128) || null;
  if (sourceInfo.source === "spotify-chrome" && mediaId && !/^spotify:(?:track:[A-Za-z0-9]{1,64}|metadata:[a-f0-9]{8})$/.test(mediaId)) return null;
  if (sourceInfo.source === "apple-music-chrome" && mediaId && !/^apple-music:(?:song:[0-9]{1,32}|metadata:[a-f0-9]{8})$/.test(mediaId)) return null;
  const duration = finite(input.duration, -1);
  const position = Math.max(0, finite(input.position));
  const sampledAt = finite(input.sampledAt, finite(input.observedAt, now));
  // A delayed page message must not acquire a fresh clock simply because the
  // worker only just received it. Future values tolerate small clock sampling
  // differences, but cannot keep a stale snapshot alive indefinitely.
  if (now - sampledAt > MAX_AGE_SECONDS || sampledAt - now > 1) return null;
  const monotonic = finite(input.sampleMonotonic, -1);
  return {
    protocolVersion: 1,
    source: sourceInfo.source,
    tabId,
    mediaId,
    title: text(input.title),
    artist: text(input.artist),
    album: text(input.album) || null,
    artworkURL: safeURL(input.artworkURL, sourceInfo.artwork),
    pageURL,
    duration: duration >= 0 ? duration : null,
    position: duration > 0 ? Math.min(position, duration) : position,
    playbackRate: Math.max(0.1, Math.min(16, finite(input.playbackRate, 1))),
    paused: input.paused !== false,
    buffering: input.buffering === true,
    isAdvertisement: input.isAdvertisement === true,
    observedAt: sampledAt,
    sampledAt,
    sampleMonotonic: monotonic >= 0 ? monotonic : null,
    documentID: text(input.documentID, 128) || null,
    clockRevision: Math.max(0, Math.floor(finite(input.clockRevision))),
    sequence: Math.max(0, Math.floor(finite(input.sequence))),
    event: text(input.event, 64) || "heartbeat",
    connected: input.connected !== false
  };
}

export function isNewerSample(snapshot, previous) {
  if (!previous || !snapshot.documentID || snapshot.documentID !== previous.documentID) return true;
  if (snapshot.sequence <= previous.sequence) return false;
  if (snapshot.sampleMonotonic !== null && previous.sampleMonotonic !== null
      && snapshot.sampleMonotonic < previous.sampleMonotonic) return false;
  return snapshot.clockRevision >= previous.clockRevision;
}

export function isPlaying(snapshot) {
  return snapshot.connected && !snapshot.paused && !snapshot.isAdvertisement && Boolean(snapshot.title);
}

export function canRetainPaused(snapshot) {
  return snapshot.connected && snapshot.paused && !snapshot.buffering && !snapshot.isAdvertisement
    && Boolean(snapshot.title) && typeof snapshot.documentID === "string" && Boolean(snapshot.documentID);
}

export function isEntryAvailable(entry, now) {
  if (!entry.snapshot.connected) return false;
  const age = now - entry.receivedAt;
  if (age <= MAX_AGE_SECONDS) return true;
  const sourceAge = age + Math.max(0, entry.sourceAgeAtReceipt ?? 0);
  return canRetainPaused(entry.snapshot) && sourceAge >= 0 && sourceAge < MAX_PAUSED_AGE_SECONDS;
}

// Native cue text is a separate bounded payload, never playback clock data.
export function normalizeNativeLyrics(input, entry, now = Date.now() / 1000) {
  const snapshot = entry?.snapshot;
  if (!input || !snapshot?.connected || snapshot.source !== SOURCE || snapshot.isAdvertisement
      || input.protocolVersion !== 1 || input.mediaId !== snapshot.mediaId
      || input.documentID !== snapshot.documentID || !snapshot.documentID
      || !Number.isInteger(input.sourceSequence) || input.sourceSequence > snapshot.sequence
      || input.sourceSequence < (entry.trackStartSequence ?? snapshot.sequence)
      || typeof input.capturedAt !== "number" || !Number.isFinite(input.capturedAt)
      || now - input.capturedAt < -1 || now - input.capturedAt > 5
      || typeof input.revision !== "string" || !/^[a-zA-Z0-9_-]{1,128}$/.test(input.revision)
      || !["timed", "untimed", "unavailable"].includes(input.status)
      || !Array.isArray(input.lines) || input.lines.length > 1200) return null;
  let previous = -1;
  const lines = [];
  for (const line of input.lines) {
    if (typeof line.text !== "string" || !line.text.trim() || line.text.length > 2000
        || /[\u0000-\u0008\u000b-\u001f\u007f]/.test(line.text)
        || !Number.isSafeInteger(line.startMilliseconds) || !Number.isSafeInteger(line.endMilliseconds)
        || line.startMilliseconds < 0 || line.startMilliseconds < previous
        || line.endMilliseconds <= line.startMilliseconds || line.endMilliseconds > 86400000
        || (snapshot.duration > 0 && line.endMilliseconds > (snapshot.duration + 2) * 1000)) return null;
    previous = line.startMilliseconds;
    lines.push({text: line.text, startMilliseconds: line.startMilliseconds, endMilliseconds: line.endMilliseconds});
  }
  if ((input.status === "timed") !== (lines.length > 0)) return null;
  const plainLines = input.plainLines ?? [];
  if (!Array.isArray(plainLines) || plainLines.length > 1200 || plainLines.some(line=>typeof line!=="string" || line.length>2000 || /[\u0000-\u0008\u000b-\u001f\u007f]/.test(line))
      || (input.status!=="untimed" && plainLines.length) || (input.attribution!==undefined && (typeof input.attribution!=="string" || input.attribution.length>256))) return null;
  const result = {type: "nativeYouTubeLyrics", protocolVersion: 1, mediaId: snapshot.mediaId,
    tabId: snapshot.tabId, documentID: snapshot.documentID, sourceSequence: input.sourceSequence,
    capturedAt: input.capturedAt, revision: input.revision, status: input.status, source: "YouTube Music", lines, plainLines,
    ...(input.attribution ? {attribution:input.attribution} : {})};
  return new TextEncoder().encode(JSON.stringify(result)).length <= 60000 ? result : null;
}

export function selectTab(entries, selectedId, now = Date.now() / 1000, preferredService = "automatic") {
  const fresh = [...entries.values()].filter(entry => isEntryAvailable(entry, now));
  // Keep isPlaying's stable start/heartbeat semantics through a stall, while
  // only advancing players can override another available playing tab.
  const playing = fresh.filter(entry => isPlaying(entry.snapshot) && !entry.snapshot.buffering);
  const paused = fresh.filter(entry => canRetainPaused(entry.snapshot));
  const candidates = playing.length ? playing : paused.length ? paused : fresh.filter(entry => entry.snapshot.title);
  const preference = playbackPreference(preferredService);
  candidates.sort((a, b) => {
    // A favorite applies only within the playing set. A paused favorite never
    // steals a song from another service, and same-service ties retain the
    // most recently started tab before using stable selection/receipt order.
    if (playing.length && preference !== "automatic") {
      const aPreferred = a.snapshot.source === preference || webSourceForURL(a.snapshot.pageURL)?.service === preference;
      const bPreferred = b.snapshot.source === preference || webSourceForURL(b.snapshot.pageURL)?.service === preference;
      if (aPreferred !== bPreferred) return aPreferred ? -1 : 1;
    }
    if (playing.length && a.startedAt !== b.startedAt) return b.startedAt - a.startedAt;
    if (a.snapshot.tabId === selectedId) return -1;
    if (b.snapshot.tabId === selectedId) return 1;
    return b.receivedAt - a.receivedAt;
  });
  return candidates[0] ?? null;
}
