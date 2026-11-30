# Current task: cut input lag and ping spikes (after v0.3.0)

Parked on 2026-12-01; pick up here. The floor is distance: NL ↔ MY is ~180 ms round trip, so
press-to-screen is ~250–300 ms (90 ms input + 20–30 ms PS5 encode + 90 ms video + ~30 ms decode
and display). Code can't beat that. The goal is to remove **spikes** and anything added on top.

Do the two free checks first, on the real setup: Tailscale direct, not relayed
(`START-PassPad.cmd doctor`), and the PS5 and host laptop wired. Then, in order:

## 1. Measure input-to-screen delay (do this first)

Every item below claims milliseconds, so we need a number to compare before and after.

- Simulator mode: draw the frame counter and the time the last input arrived onto the picture.
  Real PS5: read the time between a button press and the first video frame that changes
  (`requestVideoFrameCallback` plus a simple pixel-diff in one corner).
- Show the median and the 99th percentile in the page's details panel and log them.
- **Payoff:** no lag by itself, but it tells us which of the items below are worth it.

## 2. Controller input over a WebRTC data channel

- **Problem:** input goes over the WebSocket (TCP). One lost packet holds every later input back
  one round trip (~180 ms): the "car kept turning" hiccup.
- **Fix:** a data channel with `ordered: false, maxRetransmits: 0`. A lost frame is skipped,
  because the next one (4 ms later while moving, at least every 100 ms) carries the full state.
- **Work:** `werift` (pure TypeScript) on the server, signaled over the existing WebSocket. One
  UDP port, open to Tailscale only (like 8189). The WebSocket stays as the fallback and for
  everything else. Same rule: the server ignores frames unless that peer holds the pad.
- **Payoff:** the average stays the same. At 1% loss, the worst 1% of inputs drop from about
  360 ms to about 190 ms. At 0% loss, no change.

## 3. Warn in the page when Tailscale goes through a relay (DERP)

- The server runs `tailscale status --json` every ~30 s and reads whether each guest's peer has a
  direct `CurAddr` or only a `Relay`. If relayed, the connection banner says so and how to fix it
  (UDP 41641, router UPnP, a restart of Tailscale on both laptops).
- **Payoff:** a relay adds roughly 20–100+ ms to every input and frame. Today it's only visible
  with `doctor`, so it can quietly ruin a session.

## 4. Smaller video playout buffer, as a toggle

- `PLAYOUT_BUFFER_MS` in `public/js/video-player.js`, from 20 down to 0–10. Add a "Lowest latency"
  toggle and A/B test it with item 1.
- **Payoff:** about 10–20 ms less on video. Risk: stutter on a jittery link.

## 5. Bitrate picker and auto-suggest 720p

- Show the PS5 bitrate and let the host pick it (needs a chiaki-ng reconnect, as quality does
  now). When loss stays above ~3% for a minute, suggest 720p or a lower bitrate in the banner.
- **Payoff:** fewer freezes and keyframe stalls on a congested link. No change on a clean link.

## Not worth doing (checked)

- The loopback hops (server → chiaki-ng UDP, chiaki-ng → MediaMTX RTSP) cost well under 1 ms.
- The input poll is already 4 ms and send-on-change with Nagle off (v0.2.1).
