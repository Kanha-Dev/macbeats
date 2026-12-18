import test from "node:test";
import assert from "node:assert/strict";
import {normalizeSnapshot, selectTab, isPlaying, isNewerSample, canRetainPaused} from "./protocol.mjs";

const input = overrides => ({title: "Song", artist: "Artist", pageURL: "https://music.youtube.com/watch?v=abc", position: 42, duration: 180, paused: false, playbackRate: 1, ...overrides});
const entry = (id, receivedAt, startedAt, overrides) => ({snapshot: normalizeSnapshot(input(overrides), id, receivedAt), receivedAt, startedAt});

test("protocol clamps time and rates and rejects unsafe URLs", () => {
  const snapshot = normalizeSnapshot(input({position: 999, playbackRate: 100, artworkURL: "https://attacker.example/track", title: "  Song\u0000Title  "}), 4, 100);
  assert.equal(snapshot.position, 180);
  assert.equal(snapshot.playbackRate, 16);
  assert.equal(snapshot.artworkURL, null);
  assert.equal(snapshot.title, "Song Title");
  assert.equal(snapshot.observedAt, 100);
  assert.equal(normalizeSnapshot(input({pageURL: "https://music.youtube.com.attacker.example/"}), 4, 100), null);
  assert.equal(normalizeSnapshot(input({pageURL: "https://sub.music.youtube.com/"}), 4, 100), null);
  assert.equal(normalizeSnapshot(input(), -1, 100), null);
});

test("protocol rejects non-finite numbers and caps message fields", () => {
  const snapshot = normalizeSnapshot(input({position: Infinity, duration: NaN, title: "a".repeat(2000), sequence: -5}), 3, 100);
  assert.equal(snapshot.position, 0);
  assert.equal(snapshot.duration, null);
  assert.equal(snapshot.title.length, 512);
  assert.equal(snapshot.sequence, 0);
  assert.equal(normalizeSnapshot(input({artworkURL: "https://lh3.googleusercontent.com/image"}), 3, 100).artworkURL, "https://lh3.googleusercontent.com/image");
});

test("paused tab heartbeats cannot steal a playing tab", () => {
  const entries = new Map([[1, entry(1, 100, 90)], [2, entry(2, 101, 99, {paused: true})]]);
  assert.equal(selectTab(entries, 2, 102).snapshot.tabId, 1);
});

test("most recently started tab wins and expires when silent", () => {
  const entries = new Map([[1, entry(1, 100, 90)], [2, entry(2, 100, 95)]]);
  assert.equal(selectTab(entries, 1, 101).snapshot.tabId, 2);
  assert.equal(selectTab(entries, 2, 106), null);
  entries.set(1, entry(1, 106, 90));
  assert.equal(selectTab(entries, 2, 106).snapshot.tabId, 1);
});

test("ads and disconnects never count as playing", () => {
  assert.equal(isPlaying(normalizeSnapshot(input({isAdvertisement: true}), 1, 100)), false);
  assert.equal(isPlaying(normalizeSnapshot(input({connected: false}), 1, 100)), false);
  const entries = new Map([[1, entry(1, 100, 100, {connected: false})], [2, entry(2, 100, 90, {paused: true})]]);
  assert.equal(selectTab(entries, 1, 101).snapshot.tabId, 2);
});

test("source sampling timestamp survives transport and stale page messages are rejected", () => {
  const captured = normalizeSnapshot(input({sampledAt: 99.7, observedAt: 99.7, sampleMonotonic: 12.2, documentID: "page-1", clockRevision: 3}), 1, 100);
  assert.equal(captured.sampledAt, 99.7);
  assert.equal(captured.observedAt, 99.7);
  assert.equal(captured.sampleMonotonic, 12.2);
  assert.equal(normalizeSnapshot(input({sampledAt: 90}), 1, 100), null);
  assert.equal(normalizeSnapshot(input({sampledAt: 102}), 1, 100), null);
});

test("old sequence or monotonic samples cannot undo seek resets", () => {
  const previous = normalizeSnapshot(input({documentID: "page-1", sequence: 20, sampleMonotonic: 15, clockRevision: 3}), 1, 100);
  const make = overrides => normalizeSnapshot(input({documentID: "page-1", sequence: 21, sampleMonotonic: 16, clockRevision: 4, ...overrides}), 1, 100);
  assert.equal(isNewerSample(make({position: 80}), previous), true);
  assert.equal(isNewerSample(make({sequence: 19}), previous), false);
  assert.equal(isNewerSample(make({sampleMonotonic: 14}), previous), false);
  assert.equal(isNewerSample(make({clockRevision: 2}), previous), false);
  assert.equal(isNewerSample(make({documentID: "new-page", sequence: 1, sampleMonotonic: 0, clockRevision: 0}), previous), true);
});

test("only verified paused non-buffering non-ad documents survive a 60-second silence", () => {
  const paused = entry(1, 100, 90, {paused: true, documentID: "paused-document"});
  assert.equal(canRetainPaused(paused.snapshot), true);
  assert.equal(selectTab(new Map([[1, paused]]), 1, 160), paused);
  assert.equal(selectTab(new Map([[1, paused]]), 1, 189.999), paused);
  assert.equal(selectTab(new Map([[1, paused]]), 1, 190), null);
  assert.equal(paused.snapshot.sampledAt, 100);
  for (const overrides of [{paused: false}, {buffering: true}, {isAdvertisement: true}, {connected: false}, {documentID: null}]) {
    const excluded = entry(1, 100, 90, {paused: true, documentID: "paused-document", ...overrides});
    assert.equal(selectTab(new Map([[1, excluded]]), 1, 160), null);
  }
  const delayed = {...paused, sourceAgeAtReceipt: 4};
  assert.equal(selectTab(new Map([[1, delayed]]), 1, 185.999), delayed);
  assert.equal(selectTab(new Map([[1, delayed]]), 1, 186), null);
  const playing = entry(2, 160, 159, {documentID: "playing-document"});
  assert.equal(selectTab(new Map([[1, paused], [2, playing]]), 1, 160), playing);
  assert.equal(selectTab(new Map([[2, playing]]), 2, 165), playing);
  assert.equal(selectTab(new Map([[2, playing]]), 2, 165.001), null);
});
