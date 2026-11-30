// Controller rumble from the PS5 (via chiaki-ng and the server) on the guest's own gamepad.
import { firstPad } from './input.js';

/** Each message keeps the motors going this long; chiaki-ng repeats every ~30 ms while it rumbles. */
const RUMBLE_MS = 150;

let enabled = true;

const unit = (v) => (Number.isFinite(v) ? Math.min(1, Math.max(0, v)) : 0);

export function setRumbleEnabled(value) {
  enabled = Boolean(value);
  if (!enabled) playRumble(0, 0, true);
}

/** True when the browser exposes any way to vibrate the first pad. */
export function canRumble() {
  const pad = firstPad();
  return (
    typeof pad?.vibrationActuator?.playEffect === 'function' || typeof pad?.hapticActuators?.[0]?.pulse === 'function'
  );
}

/**
 * Strong (left, low) and weak (right, high) motor strengths, 0-1. Chrome and Edge use
 * `vibrationActuator`; Firefox has the older `hapticActuators[0].pulse()`.
 */
export function playRumble(left, right, force = false) {
  if (!enabled && !force) return;
  const pad = firstPad();
  if (!pad) return;
  const strong = unit(left);
  const weak = unit(right);
  const on = strong > 0 || weak > 0;
  try {
    const actuator = pad.vibrationActuator;
    if (actuator?.playEffect) {
      const done = on
        ? actuator.playEffect('dual-rumble', { duration: RUMBLE_MS, strongMagnitude: strong, weakMagnitude: weak })
        : (actuator.reset?.() ??
          actuator.playEffect('dual-rumble', { duration: 0, strongMagnitude: 0, weakMagnitude: 0 }));
      // A newer effect "preempts" the running one: that rejection is expected.
      done?.catch?.(() => {});
      return;
    }
    pad.hapticActuators?.[0]?.pulse?.(Math.max(strong, weak), on ? RUMBLE_MS : 0)?.catch?.(() => {});
  } catch {
    // No rumble on this pad or browser: play on without it.
  }
}
