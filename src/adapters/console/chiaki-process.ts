import { type ChildProcess, execFile, spawn } from 'node:child_process';
import { existsSync } from 'node:fs';
import type { Quality } from '../config/env-config.ts';
import { discoverPs5, type Ps5Answer } from './ps5-discovery.ts';

export type ChiakiStatus = 'missing' | 'unpaired' | 'idle' | 'connecting' | 'streaming';

type ChiakiProcessOptions = {
  exe: string;
  ps5Ip: string;
  inputPort: number;
  /** rtsp:// URL with the publisher's credentials; given to chiaki-ng in its environment only. */
  streamOutUrl: string;
  quality: Quality;
  bitrate: Record<Quality, number>;
  onStatus: (status: ChiakiStatus, quality: Quality) => void;
  /** chiaki-ng's own output, line by line (for the error log). */
  onLog?: (line: string) => void;
  /** True once MediaMTX sees the console video. */
  isVideoUp: () => boolean;
  /** 1080p that shows no picture by then (or loses it for that long) drops to 720p once. */
  fallbackAfterMs?: number;
  /** Finds the PS5 on the home network (replaceable in tests). */
  discover?: (target?: string) => Promise<Ps5Answer | null>;
  /** The router gave the PS5 a new address and it was found there. */
  onPs5Moved?: (ip: string) => void;
};

const SETTINGS_KEY = String.raw`HKCU\Software\Chiaki\Chiaki\settings`;

/** "Host: Living Room PS5 \n" lines from `chiaki.exe list`. */
export function parseHostList(output: string): string[] {
  return output
    .split(/\r?\n/)
    .map((line) => /^Host:\s*(.*?)\s*$/.exec(line)?.[1] ?? '')
    .filter(Boolean);
}

/**
 * Registry values chiaki-ng reads for a PS5 on the same network. H.264 is forced: browsers cannot
 * play the PS5's default HEVC over WebRTC, and the stream-out patch only forwards H.264.
 */
export function chiakiSettings(quality: Quality, bitrate: number): Array<[name: string, type: string, data: string]> {
  return [
    ['resolution_local_ps5', 'REG_SZ', quality],
    ['fps_local_ps5', 'REG_DWORD', '60'],
    ['codec_local_ps5', 'REG_SZ', 'h264'],
    ['bitrate_local_ps5', 'REG_DWORD', String(bitrate)],
  ];
}

const run = (file: string, args: string[]) =>
  new Promise<string>((resolve, reject) => {
    execFile(file, args, { timeout: 15_000, windowsHide: true }, (error, stdout) =>
      error ? reject(error) : resolve(stdout),
    );
  });

/**
 * Starts and stops the patched chiaki-ng on the host's "Connect PS5" / "Disconnect" buttons,
 * restarts it if it crashes while wanted, and falls back from 1080p to 720p when the higher
 * quality never produces a picture.
 */
export class ChiakiProcess {
  readonly #o: Required<ChiakiProcessOptions>;
  #child: ChildProcess | null = null;
  #wanted = false;
  #quality: Quality;
  #status: ChiakiStatus = 'idle';
  #watch: ReturnType<typeof setInterval> | null = null;
  #ps5Ip: string;

  constructor(options: ChiakiProcessOptions) {
    this.#o = { fallbackAfterMs: 25_000, onLog: () => {}, discover: discoverPs5, onPs5Moved: () => {}, ...options };
    this.#quality = options.quality;
    this.#ps5Ip = options.ps5Ip;
    if (!existsSync(options.exe)) this.#status = 'missing';
  }

  get status(): ChiakiStatus {
    return this.#status;
  }

  get quality(): Quality {
    return this.#quality;
  }

  async connect(): Promise<void> {
    if (this.#wanted) return;
    this.#wanted = true;
    await this.#start();
  }

  disconnect(): void {
    this.#wanted = false;
    this.#stopWatch();
    this.#child?.kill();
    this.#child = null;
    this.#set('idle');
  }

  /** Switches quality; reconnects when streaming so it takes effect. */
  async setQuality(quality: Quality): Promise<void> {
    if (quality === this.#quality) return;
    this.#quality = quality;
    this.#set(this.#status);
    if (this.#wanted) {
      this.#child?.kill();
      // The exit handler restarts it with the new settings.
    }
  }

  async #start(): Promise<void> {
    if (!this.#wanted) return;
    if (!existsSync(this.#o.exe)) return this.#set('missing');
    let hosts: string[];
    try {
      hosts = parseHostList(await run(this.#o.exe, ['list']));
    } catch {
      hosts = [];
    }
    if (!this.#wanted) return;
    if (hosts.length === 0) {
      this.#wanted = false;
      return this.#set('unpaired');
    }
    this.#set('connecting');
    const ps5 = await this.#findPs5();
    if (!this.#wanted) return;
    // With several paired consoles, use the one that answered; chiaki-ng names hosts by host-name.
    const nickname = (ps5 && hosts.find((h) => h === ps5.name)) ?? hosts[0] ?? '';
    await this.#writeSettings();
    if (!this.#wanted || this.#child) return;
    const child = spawn(this.#o.exe, ['--exit-app-on-stream-exit', 'stream', nickname, this.#ps5Ip], {
      env: {
        ...process.env,
        CHIAKI_NET_INPUT_PORT: String(this.#o.inputPort),
        CHIAKI_STREAM_OUT_URL: this.#o.streamOutUrl,
      },
      stdio: ['ignore', 'pipe', 'pipe'],
      windowsHide: false,
    });
    this.#child = child;
    for (const stream of [child.stdout, child.stderr]) {
      let rest = '';
      stream?.on('data', (chunk: Buffer) => {
        const lines = (rest + chunk.toString('utf8')).split(/\r?\n/);
        rest = lines.pop() ?? '';
        for (const line of lines) if (line.trim()) this.#o.onLog(line);
      });
    }
    child.on('error', (error) => this.#o.onLog(`could not start: ${error.message}`));
    child.on('exit', (code) => {
      if (this.#child !== child) return;
      if (this.#wanted) this.#o.onLog(`exited with code ${code ?? 'none'}`);
      this.#child = null;
      this.#stopWatch();
      if (!this.#wanted) return this.#set('idle');
      // Crashed, the console slept, or a quality change: try again shortly.
      this.#set('connecting');
      setTimeout(() => void this.#start(), 3000).unref();
    });
    this.#watchVideo();
  }

  /** Asks the saved address first; if nothing answers, searches the network in case the PS5 moved. */
  async #findPs5(): Promise<Ps5Answer | null> {
    const here = await this.#o.discover(this.#ps5Ip).catch(() => null);
    if (here) return here;
    const anywhere = await this.#o.discover().catch(() => null);
    if (anywhere && anywhere.ip !== this.#ps5Ip) {
      this.#o.onLog(`PS5 moved from ${this.#ps5Ip} to ${anywhere.ip}`);
      this.#ps5Ip = anywhere.ip;
      this.#o.onPs5Moved(anywhere.ip);
    }
    return anywhere;
  }

  #watchVideo(): void {
    this.#stopWatch();
    // Counts from the start, and again from the last moment a picture was seen.
    let lastGoodAt = Date.now();
    this.#watch = setInterval(() => {
      if (this.#o.isVideoUp()) {
        lastGoodAt = Date.now();
        return this.#set('streaming');
      }
      if (this.#status === 'streaming') this.#set('connecting');
      if (this.#quality === '1080p' && Date.now() - lastGoodAt > this.#o.fallbackAfterMs) {
        console.warn('No picture at 1080p: falling back to 720p.');
        void this.setQuality('720p');
      }
    }, 1000);
    this.#watch.unref();
  }

  #stopWatch(): void {
    if (this.#watch) clearInterval(this.#watch);
    this.#watch = null;
  }

  async #writeSettings(): Promise<void> {
    if (process.platform !== 'win32') return;
    for (const [name, type, data] of chiakiSettings(this.#quality, this.#o.bitrate[this.#quality])) {
      try {
        await run('reg.exe', ['add', SETTINGS_KEY, '/v', name, '/t', type, '/d', data, '/f']);
      } catch (error) {
        console.warn(`Could not set chiaki-ng ${name}: ${(error as Error).message}`);
      }
    }
  }

  #set(status: ChiakiStatus): void {
    this.#status = status;
    this.#o.onStatus(status, this.#quality);
  }
}
