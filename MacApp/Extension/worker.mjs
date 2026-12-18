import {HOST_NAME, normalizeSnapshot, normalizeNativeLyrics, selectTab, isPlaying, isNewerSample, canRetainPaused, isEntryAvailable, webSourceForURL, playbackPreference} from "./protocol.mjs";
import "./lyrics-protocol.js";

const lyricsProtocol = globalThis.MacBeatsLyricsProtocol;

const entries = new Map();
const retiredDocuments = new Map();
const monotonicNow = () => performance.now() / 1000;
let selectedId = null;
let preferredService = "automatic";
let nativePort = null;
let lastAttempt = -Infinity;
let lastError = "Waiting for music";
let lastSent = null;
let lastPausedKeepalive = -Infinity;
const pendingCommands = new Set();
const completedCommands = new Set();
let lyricsPublication = null;
const lyricsDeliveries = new Map();
const lyricsInFlight = new Set();
const lyricsRetryAfter = new Map();
const lyricsStatusReplies = new Set();
const nativeLyricsByTab = new Map();
let nativeLyricsMarker = null;
let pendingNativeLyrics = null;
let rejectedNativeSource = null;

const nativeSourceKey = snapshot => `${snapshot.tabId}|${snapshot.documentID}|${snapshot.sequence}`;

function sendNativeLyrics(entry) {
  const value = nativeLyricsByTab.get(entry.snapshot.tabId);
  if (!nativePort || !value || !entry.snapshot.connected || entry.snapshot.isAdvertisement
      || value.mediaId !== entry.snapshot.mediaId || value.documentID !== entry.snapshot.documentID) return;
  const marker = `${value.tabId}|${value.documentID}|${value.mediaId}|${value.revision}`;
  const sourceKey = nativeSourceKey(entry.snapshot);
  if (nativeLyricsMarker === marker || pendingNativeLyrics || rejectedNativeSource === sourceKey) return;
  try {
    // Static cue data may be retransmitted after a native reconnect. Keep its
    // capture time; bind this publication to the current admitted source tuple.
    pendingNativeLyrics = {marker, sourceKey, revision: value.revision, mediaId: value.mediaId,
      tabId: value.tabId, documentID: value.documentID, sequence: entry.snapshot.sequence};
    nativePort.postMessage({...value, sourceSequence: entry.snapshot.sequence, publishedAt: Date.now() / 1000});
  } catch { nativePort = null; pendingNativeLyrics = null; }
}

function deliverLyricsToTab(tabId, entry, force = false) {
  if (entry.snapshot.source !== "youtube-music-chrome") return;
  if (!lyricsPublication || lyricsPublication.expiresAt <= Date.now() / 1000) return;
  const marker = `${entry.snapshot.documentID}|${lyricsPublication.revision}|${lyricsPublication.expiresAt}`;
  if (!force && lyricsDeliveries.get(tabId) === marker) return;
  if (lyricsInFlight.has(tabId) || (!force && (lyricsRetryAfter.get(tabId) ?? 0) > monotonicNow())) return;
  const publication = lyricsPublication;
  const options = {frameId: 0};
  if (entry.snapshot.documentID) options.documentId = entry.snapshot.documentID;
  lyricsInFlight.add(tabId);
  chrome.tabs.sendMessage(tabId, {type: "lyricsPublication", publication}, options)
    .then(response => {
      // A content listener can exist before its panel has initialized. Marking
      // an unmounted/invalidated listener as delivered loses native changes.
      if (response?.ok && response.revision === publication.revision && response.mode === publication.mode) {
        lyricsDeliveries.set(tabId, marker); lyricsRetryAfter.delete(tabId);
      } else lyricsRetryAfter.set(tabId, monotonicNow() + 1);
    }).catch(() => lyricsRetryAfter.set(tabId, monotonicNow() + 1))
    .finally(() => lyricsInFlight.delete(tabId));
}

function acceptLyrics(value) {
  const valid = lyricsProtocol.validatePublication(value);
  if (!valid) return;
  lyricsPublication = valid;
  for (const [tabId, entry] of entries) deliverLyricsToTab(tabId, entry);
  for (const respond of lyricsStatusReplies) respond(valid);
  lyricsStatusReplies.clear();
}

function trustedPageSender(sender) {
  if (sender.id !== chrome.runtime.id || sender.frameId !== 0 || !sender.tab
      || (sender.documentLifecycle && sender.documentLifecycle !== "active")) return false;
  try { return !!webSourceForURL(sender.url); }
  catch { return false; }
}

async function deliverCommand(command) {
  if (!command || typeof command.id !== "string" || command.id.length > 128
      || pendingCommands.has(command.id) || completedCommands.has(command.id)) return;
  const selected = selectTab(entries, selectedId, monotonicNow(), preferredService);
  if (!selected || command.tabId !== selected.snapshot.tabId || !selected.snapshot.connected
      || (command.documentID && command.documentID !== selected.snapshot.documentID)) return;
  const age = Date.now() / 1000 - command.createdAt;
  if (!Number.isFinite(age) || age < -1 || age > 3) return;
  pendingCommands.add(command.id);
  const tabId = selected.snapshot.tabId;
  const documentID = selected.snapshot.documentID;
  let result;
  try {
    const options = {frameId: 0};
    if (documentID) options.documentId = documentID;
    const response = await chrome.tabs.sendMessage(tabId, {type: "command", command}, options);
    if (!response || response.id !== command.id || typeof response.ok !== "boolean") throw new Error("No valid page acknowledgment");
    result = {type: "commandResult", id: command.id, tabId, documentID, ok: response.ok,
      delivered: response.delivered !== false, ...(response.error ? {error: String(response.error).slice(0, 256)} : {})};
    if (result.delivered) {
      completedCommands.add(command.id);
      if (completedCommands.size > 64) completedCommands.delete(completedCommands.values().next().value);
    }
  } catch {
    result = {type: "commandResult", id: command.id, tabId, documentID, ok: false,
      delivered: false, error: "Refresh the music tab to connect playback controls"};
  } finally {
    pendingCommands.delete(command.id);
  }
  try { nativePort?.postMessage(result); } catch { /* Next snapshot reconnects. */ }
}

function connectHost() {
  if (nativePort) return nativePort;
  const now = monotonicNow();
  if (now - lastAttempt < 5) return null;
  lastAttempt = now;
  try {
    const port = chrome.runtime.connectNative(HOST_NAME);
    nativePort = port;
    port.onMessage.addListener(message => {
      if (nativePort === port && pendingNativeLyrics && message?.nativeLyricsRevision === pendingNativeLyrics.revision
          && message.mediaId === pendingNativeLyrics.mediaId && message.tabId === pendingNativeLyrics.tabId
          && message.documentID === pendingNativeLyrics.documentID && message.sourceSequence === pendingNativeLyrics.sequence && message.ok === true) {
        nativeLyricsMarker = pendingNativeLyrics.marker; pendingNativeLyrics = null; rejectedNativeSource = null;
      } else if (nativePort === port && pendingNativeLyrics && ["invalid-native-lyrics", "stale-native-lyrics-source"].includes(message?.error)) {
        rejectedNativeSource = pendingNativeLyrics.sourceKey; pendingNativeLyrics = null;
      }
      if (nativePort === port && message?.playbackPreference) {
        const next = playbackPreference(message.playbackPreference.preferredService);
        if (next !== preferredService) { preferredService = next; publish(); }
      }
      if (message?.ok === true) {
        lastError = "";
        chrome.action.setBadgeText({text: ""});
      }
      if (message?.command) void deliverCommand(message.command);
      if (message?.lyricsPublication) acceptLyrics(message.lyricsPublication);
    });
    port.onDisconnect.addListener(() => {
      const reason = chrome.runtime.lastError?.message || "Native host disconnected";
      if (nativePort === port) nativePort = null;
      nativeLyricsMarker = null;
      pendingNativeLyrics = null; rejectedNativeSource = null;
      lastError = reason;
      chrome.action.setBadgeBackgroundColor({color: "#C8406E"});
      chrome.action.setBadgeText({text: "!"});
    });
    return port;
  } catch (error) {
    nativePort = null;
    lastError = String(error.message || error);
    return null;
  }
}

function publish() {
  const now = Date.now() / 1000;
  const selected = selectTab(entries, selectedId, monotonicNow(), preferredService);
  if (!selected) {
    if (lastSent?.connected) send({...lastSent, connected: false, paused: true, event: "disconnected", observedAt: now, sampledAt: now});
    selectedId = null;
    return;
  }
  selectedId = selected.snapshot.tabId;
  send(selected.snapshot);
  sendNativeLyrics(selected);
  // Browser background timer throttling can silence a legitimately paused
  // page for a minute. This packet proves worker/host transport liveness; it
  // contains no playback time and never renews the original source sample.
  const tick = monotonicNow();
  if (nativePort && canRetainPaused(selected.snapshot) && tick - selected.receivedAt >= 2
      && tick - lastPausedKeepalive >= 2) {
    try {
      nativePort.postMessage({type: "pausedKeepalive", tabId: selected.snapshot.tabId,
        documentID: selected.snapshot.documentID, sequence: selected.snapshot.sequence, publishedAt: now});
      lastPausedKeepalive = tick;
    } catch (error) { nativePort = null; lastError = String(error.message || error); }
  }
}

function send(snapshot) {
  // A heartbeat from another tab or the expiry timer must not rewrite an old
  // sample with a fresh native receivedAt and repeatedly reset interpolation.
  if (nativePort && lastSent?.tabId === snapshot.tabId && lastSent?.sequence === snapshot.sequence
      && lastSent?.documentID === snapshot.documentID && lastSent?.observedAt === snapshot.observedAt
      && lastSent?.connected === snapshot.connected) return;
  const port = connectHost();
  if (!port) return;
  try {
    port.postMessage(snapshot);
    lastSent = snapshot;
    lastError = "";
    chrome.action.setBadgeText({text: ""});
  } catch (error) {
    nativePort = null;
    lastError = String(error.message || error);
  }
}

chrome.runtime.onMessage.addListener((message, sender, reply) => {
  if (message?.type === "status" && sender.id === chrome.runtime.id && !sender.tab) {
    reply({connected: !!nativePort, error: lastError, snapshot: lastSent, extensionId: chrome.runtime.id,
      lyricsMode: lyricsPublication?.mode ?? "macBeats", preferredService});
    return false;
  }
  const isYouTubeSender = trustedPageSender(sender) && webSourceForURL(sender.url)?.service === "youtubeMusic";
  if (message?.type === "lyricsStatus" && isYouTubeSender) {
    const entry = entries.get(sender.tab.id);
    if (entry) deliverLyricsToTab(sender.tab.id, entry, true);
    const port = connectHost();
    // Also return the latest publication directly over the requesting content
    // script's channel. This repairs a lost push without relying on playback or
    // selected-tab traffic and never emits a preference change.
    let completed = false;
    const respond = publication => {
      if (completed) return;
      completed = true; clearTimeout(timeout); lyricsStatusReplies.delete(respond);
      reply({ok: !!port, publication: publication?.expiresAt > Date.now() / 1000 ? publication : null});
    };
    const timeout = setTimeout(() => respond(lyricsPublication), 1200);
    lyricsStatusReplies.add(respond);
    try {
      if (!port) throw new Error("Mac bridge disconnected");
      port.postMessage({type: "lyricsStatus"});
    } catch { respond(lyricsPublication); }
    return true;
  }
  if (message?.type === "lyricsPreference" && isYouTubeSender && lyricsProtocol.mode(message.mode)) {
    const style = message.style === undefined ? undefined : lyricsProtocol.canonicalStyle?.(message.style);
    if (message.style !== undefined && !style) return false;
    if (message.textMode !== undefined && !lyricsProtocol.textMode(message.textMode)) return false;
    const entry = entries.get(sender.tab.id);
    if (entry && sender.documentId && sender.documentId !== entry.snapshot.documentID) return false;
    const port = connectHost();
    try {
      if (!port) throw new Error("Mac bridge disconnected");
      port.postMessage({type: "lyricsPreference", id: crypto.randomUUID(), mode: message.mode,
        ...(style !== undefined ? {style} : {}),
        ...(message.textMode !== undefined ? {textMode: message.textMode} : {}),
        createdAt: Date.now() / 1000, mediaId: entry?.snapshot.mediaId ?? null, tabId: sender.tab.id});
      reply({ok: true});
    } catch { reply({ok: false, error: "Open Mac Beats to change lyrics mode"}); }
    return false;
  }
  if (message?.type === "nativeYouTubeLyrics" && isYouTubeSender) {
    const entry = entries.get(sender.tab.id);
    if (!entry || !isEntryAvailable(entry, monotonicNow())
        || (sender.documentId && sender.documentId !== entry.snapshot.documentID)) return false;
    // Chrome's document identity overrides the page-generated UUID on BOTH
    // source and cue messages. Never compare those two different namespaces.
    const payload = sender.documentId ? {...message.payload, documentID: sender.documentId} : message.payload;
    const value = normalizeNativeLyrics(payload, entry);
    if (!value) return false;
    nativeLyricsByTab.set(sender.tab.id, value);
    publish();
    return false;
  }
  if (message?.type !== "playback" || !trustedPageSender(sender)) return false;
  const now = Date.now() / 1000;
  const snapshot = normalizeSnapshot(message.snapshot, sender.tab.id, now);
  if (!snapshot || webSourceForURL(sender.url)?.source !== snapshot.source) return false;
  if (sender.documentId) snapshot.documentID = sender.documentId;
  const previous = entries.get(sender.tab.id);
  if (snapshot.documentID && retiredDocuments.get(sender.tab.id)?.has(snapshot.documentID)) return false;
  if (!isNewerSample(snapshot, previous?.snapshot)) return false;
  if (previous?.snapshot.documentID && snapshot.documentID && previous.snapshot.documentID !== snapshot.documentID) {
    const retired = retiredDocuments.get(sender.tab.id) || new Set();
    retired.add(previous.snapshot.documentID);
    if (retired.size > 16) retired.delete(retired.values().next().value);
    retiredDocuments.set(sender.tab.id, retired);
  }
  const receivedAt = monotonicNow();
  const sameTrack = previous?.snapshot.mediaId === snapshot.mediaId
    && previous?.snapshot.documentID === snapshot.documentID
    && previous?.snapshot.isAdvertisement === snapshot.isAdvertisement && snapshot.connected;
  if (!sameTrack) {
    nativeLyricsByTab.delete(sender.tab.id); nativeLyricsMarker = null;
    if (pendingNativeLyrics?.tabId === sender.tab.id) pendingNativeLyrics = null;
    rejectedNativeSource = null;
  }
  const sameDocument = previous?.snapshot.documentID === snapshot.documentID && previous?.snapshot.source === snapshot.source;
  const started = isPlaying(snapshot) && (!sameDocument || !previous || !isPlaying(previous.snapshot));
  const lastPlayingSince = started ? snapshot.sampledAt : sameDocument ? previous?.lastPlayingSince : undefined;
  // This field belongs to worker arbitration, never page data. It survives
  // selection/preference changes and buffering, so the native router cannot
  // mistake an older hidden web player for a newly started one.
  if (Number.isFinite(lastPlayingSince)) snapshot.playbackStartedAt = lastPlayingSince;
  entries.set(sender.tab.id, {snapshot, receivedAt, sourceAgeAtReceipt: Math.max(0, now-snapshot.sampledAt),
    trackStartSequence: sameTrack ? previous.trackStartSequence : snapshot.sequence,
    lastPlayingSince, startedAt: started ? receivedAt : previous?.startedAt ?? 0});
  deliverLyricsToTab(sender.tab.id, entries.get(sender.tab.id));
  publish();
  return false;
});

chrome.tabs.onRemoved.addListener(tabId => {
  nativeLyricsByTab.delete(tabId);
  if (pendingNativeLyrics?.tabId === tabId) pendingNativeLyrics = null;
  entries.delete(tabId); retiredDocuments.delete(tabId); lyricsDeliveries.delete(tabId);
  lyricsRetryAfter.delete(tabId); publish();
});
chrome.tabs.onUpdated.addListener((tabId, change) => {
  if (change.url && (!webSourceForURL(change.url)
      || webSourceForURL(change.url)?.source !== entries.get(tabId)?.snapshot.source)) {
    nativeLyricsByTab.delete(tabId);
    if (pendingNativeLyrics?.tabId === tabId) pendingNativeLyrics = null;
    entries.delete(tabId);
    publish();
  }
});
// A connected native port keeps a MV3 worker alive. This timer expires closed
// or frozen tabs even when their final pagehide notification was not delivered.
setInterval(() => {
  const now = monotonicNow();
  for (const [tabId, entry] of entries) if (now - entry.receivedAt > 10 && !isEntryAvailable(entry, now)) entries.delete(tabId);
  publish();
}, 1000);
