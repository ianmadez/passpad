// Page sounds (request chime, turn countdown) on one shared AudioContext.

/** Browsers cap how many contexts can exist, and each holds an audio thread. */
let ctx = null;
let sinkId = '';

function context() {
  ctx ??= new AudioContext();
  void ctx.resume();
  if (sinkId && typeof ctx.setSinkId === 'function') ctx.setSinkId(sinkId).catch(() => {});
  return ctx;
}

/** Sends page sounds to the same output as the game audio, where the browser allows it. */
export function setChimeSink(id) {
  sinkId = id;
  if (ctx && typeof ctx.setSinkId === 'function') ctx.setSinkId(id).catch(() => {});
}

/**
 * One soft bell note: a sine plus a quiet octave, 4 ms attack and a fast exponential fade, so it
 * reads as a "tink" rather than a beep and never masks the game.
 */
function bell(audio, freq, at, gain, length = 0.22) {
  for (const [mult, share] of [
    [1, 1],
    [2, 0.18],
  ]) {
    const osc = audio.createOscillator();
    const amp = audio.createGain();
    osc.type = 'sine';
    osc.frequency.value = freq * mult;
    amp.gain.setValueAtTime(0.0001, at);
    amp.gain.exponentialRampToValueAtTime(gain * share, at + 0.004);
    amp.gain.exponentialRampToValueAtTime(0.0001, at + length);
    osc.connect(amp).connect(audio.destination);
    osc.start(at);
    osc.stop(at + length + 0.02);
  }
}

function play(notes) {
  try {
    const audio = context();
    const now = audio.currentTime + 0.01;
    for (const [freq, offset, gain, length] of notes) bell(audio, freq, now + offset, gain, length);
  } catch {
    // No audio: the toast and the on-screen countdown are enough.
  }
}

/** Two rising notes: someone asked for the pad. */
export function requestChime() {
  play([
    [660, 0, 0.12, 0.3],
    [880, 0.15, 0.12, 0.3],
  ]);
}

/**
 * Turn countdown, called once per second from 10 down to 0. 10-4 are a quiet high tick, 3-1 a
 * step brighter, and 0 a short two-note "done" so the hand-over is clear without an alarm.
 */
export function countdownTick(secondsLeft) {
  if (secondsLeft > 3) play([[1568, 0, 0.035, 0.16]]);
  else if (secondsLeft > 0) play([[1760, 0, 0.055, 0.2]]);
  else
    play([
      [2093, 0, 0.06, 0.28],
      [2637, 0.11, 0.06, 0.4],
    ]);
}
