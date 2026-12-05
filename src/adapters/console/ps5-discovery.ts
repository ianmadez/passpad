import { createSocket } from 'node:dgram';

const DISCOVERY_PORT = 9302;
const SEARCH = Buffer.from('SRCH * HTTP/1.1\ndevice-discovery-protocol-version:00030010\n');

export type Ps5Answer = { ip: string; name: string };

/** Reads the console's discovery reply ("HTTP/1.1 200 Ok\nhost-name:PS5-123\n..."). */
export function parseDiscoveryReply(text: string): { name: string } | null {
  if (!/^HTTP\/1\.1 (200|620)/.test(text)) return null;
  const name = /^host-name:(.+)$/m.exec(text)?.[1]?.trim() ?? '';
  return { name };
}

/**
 * Asks a PlayStation to answer (awake or in rest mode). With a target only that address is asked;
 * without one the whole home network is, so a PS5 that got a new address from the router is found.
 */
export function discoverPs5(target?: string, timeoutMs = 2500): Promise<Ps5Answer | null> {
  return new Promise((resolve) => {
    const socket = createSocket('udp4');
    let done = false;
    const finish = (answer: Ps5Answer | null) => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      socket.close();
      resolve(answer);
    };
    const timer = setTimeout(() => finish(null), timeoutMs);
    socket.on('error', () => finish(null));
    socket.on('message', (data, from) => {
      const reply = parseDiscoveryReply(data.toString('utf8'));
      if (reply && (!target || from.address === target)) finish({ ip: from.address, name: reply.name });
    });
    socket.bind(0, () => {
      try {
        socket.setBroadcast(true);
      } catch {
        // Only needed for the network-wide search.
      }
      socket.send(SEARCH, DISCOVERY_PORT, target ?? '255.255.255.255', (error) => {
        if (error) finish(null);
      });
    });
  });
}
