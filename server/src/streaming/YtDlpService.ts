import { execFile } from 'child_process';

export interface AudioSource {
  url: string;
  /** Headers yt-dlp says the URL must be fetched with (notably User-Agent). */
  headers: Record<string, string>;
}

/** YouTube refuses this whole network, so trying other songs won't help. */
export class YouTubeBlockedError extends Error {}

interface CacheEntry extends AudioSource {
  expiresAt: number;
}

interface Attempt {
  name: string;
  args: string[];
}

const COOKIES = ['--cookies-from-browser', 'chrome'];

// Tried in order until one gives a URL that YouTube actually serves.
const ATTEMPTS: Attempt[] = [
  // Needs neither login nor PO token.
  { name: 'visionos', args: ['--extractor-args', 'youtube:player_client=visionos'] },
  // A logged-in browser gets past "Sign in to confirm you're not a bot".
  { name: 'chrome-cookies', args: COOKIES },
  // yt-dlp's own defaults, which are updated as YouTube changes.
  { name: 'default', args: [] },
];

export class YtDlpService {
  private cache = new Map<string, CacheEntry>();
  private pending = new Map<string, Promise<AudioSource>>();
  private readonly ttl = 5 * 60 * 1000; // 5 minutes

  constructor() {
    setInterval(() => this.cleanup(), 60_000);
  }

  async getAudio(videoId: string): Promise<AudioSource> {
    const cached = this.cache.get(videoId);
    if (cached && Date.now() < cached.expiresAt) return cached;

    // Share one lookup between a prefetch and the playback that follows it.
    let lookup = this.pending.get(videoId);
    if (!lookup) {
      lookup = this.resolve(videoId).finally(() => this.pending.delete(videoId));
      this.pending.set(videoId, lookup);
    }
    return lookup;
  }

  /** Forget a URL that stopped working, so the next lookup gets a new one. */
  invalidate(videoId: string): void {
    this.cache.delete(videoId);
  }

  // Pre-fetch in background, ignore errors
  prefetch(videoId: string): void {
    this.getAudio(videoId).catch(() => {});
  }

  private async resolve(videoId: string): Promise<AudioSource> {
    const failures: string[] = [];
    for (const attempt of ATTEMPTS) {
      try {
        const source = await this.run(videoId, attempt.args);
        await this.probe(source);
        this.cache.set(videoId, { ...source, expiresAt: Date.now() + this.ttl });
        return source;
      } catch (err) {
        failures.push(`${attempt.name}: ${err instanceof Error ? err.message : String(err)}`);
      }
    }
    console.error(`No playable audio for ${videoId}:\n  ${failures.join('\n  ')}`);
    const detail = failures.join(' | ');
    throw /not a bot/i.test(detail) ? new YouTubeBlockedError(detail) : new Error(detail);
  }

  /** YouTube can hand out URLs that answer 403, so check before using one. */
  private async probe(source: AudioSource): Promise<void> {
    const res = await fetch(source.url, {
      headers: { ...source.headers, Range: 'bytes=0-1' },
      signal: AbortSignal.timeout(8_000),
    });
    await res.body?.cancel();
    if (!res.ok) throw new Error(`YouTube answered ${res.status} for the audio URL`);
  }

  private run(videoId: string, extraArgs: string[]): Promise<AudioSource> {
    const args = [
      '--print', '%(.{url,http_headers})j',
      '-f', 'bestaudio[ext=m4a]/bestaudio[ext=webm]/bestaudio',
      '--no-playlist',
      '--no-warnings',
      ...extraArgs,
      `https://www.youtube.com/watch?v=${videoId}`,
    ];
    return new Promise((resolve, reject) => {
      execFile('yt-dlp', args, { timeout: 20_000 }, (error, stdout, stderr) => {
        if (error) {
          const reason = stderr.split('\n').find(l => l.startsWith('ERROR:')) ?? error.message;
          return reject(new Error(reason.slice(0, 200)));
        }
        try {
          const info = JSON.parse(stdout.trim().split('\n')[0]);
          if (!info.url) throw new Error('no url');
          resolve({ url: info.url, headers: info.http_headers ?? {} });
        } catch {
          reject(new Error('yt-dlp returned no audio URL'));
        }
      });
    });
  }

  private cleanup(): void {
    const now = Date.now();
    for (const [key, entry] of this.cache) {
      if (now > entry.expiresAt) this.cache.delete(key);
    }
  }
}
