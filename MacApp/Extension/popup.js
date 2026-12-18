chrome.runtime.sendMessage({type: "status"}).then(status => {
  document.getElementById("status").textContent = status.connected ? "Connected to Mac Beats" : "Open Mac Beats to connect";
  document.getElementById("track").textContent = status.snapshot?.title
    ? `${status.snapshot.title} — ${status.snapshot.artist || "Unknown artist"}${status.snapshot.paused ? " · Paused" : ""}`
    : "Waiting for YouTube Music, Spotify or Apple Music";
  document.getElementById("error").textContent = status.error || "";
  document.getElementById("error-details").hidden = !status.error;
}).catch(error => {
  document.getElementById("status").textContent = "Open Mac Beats to connect";
  document.getElementById("error").textContent = String(error.message || error);
  document.getElementById("error-details").hidden = false;
});
