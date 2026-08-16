const API = 'https://api.figma.com/v1';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

/**
 * Raised when Figma reports a rate limit it will not clear within this run. The image
 * render endpoint on the free tier can return a Retry-After measured in days, which no
 * amount of local backoff will survive, so callers need to skip rather than retry.
 */
export class RateLimitError extends Error {
  constructor(path, retryAfterSeconds) {
    const days = retryAfterSeconds ? (retryAfterSeconds / 86_400).toFixed(1) : null;
    super(
      `Figma rate limit on ${path}` +
        (retryAfterSeconds ? ` (Retry-After ${retryAfterSeconds}s, about ${days} days)` : ''),
    );
    this.name = 'RateLimitError';
    this.retryAfterSeconds = retryAfterSeconds ?? null;
  }
}

/**
 * Figma REST client. Retries on 429 and 5xx with exponential backoff, since
 * image exports are rate limited and routinely need a second attempt.
 */
export class FigmaClient {
  constructor(token, fileKey, { retries = 8, timeoutMs = 300_000 } = {}) {
    this.token = token;
    this.fileKey = fileKey;
    this.retries = retries;
    this.timeoutMs = timeoutMs;
  }

  async #request(path) {
    let lastError;
    for (let attempt = 0; attempt <= this.retries; attempt++) {
      if (attempt > 0) await sleep(Math.min(2 ** attempt * 500, 30_000));
      try {
        const res = await fetch(`${API}${path}`, {
          headers: { 'X-Figma-Token': this.token },
          signal: AbortSignal.timeout(this.timeoutMs),
        });
        if (res.status === 429) {
          const retryAfter = Number(res.headers.get('retry-after')) || null;
          // Anything beyond a minute will outlast this process; surface it immediately
          // so the caller can skip the step instead of sleeping pointlessly.
          if (retryAfter && retryAfter > 60) throw new RateLimitError(path, retryAfter);
          lastError = new RateLimitError(path, retryAfter);
          continue;
        }
        if (res.status >= 500) {
          lastError = new Error(`Figma ${res.status} on ${path}`);
          continue;
        }
        const body = await res.json();
        if (!res.ok || body.error) {
          throw new Error(
            `Figma ${res.status} on ${path}: ${body.message ?? res.statusText}`,
          );
        }
        return body;
      } catch (err) {
        // Client errors and long rate limits are final; retrying only wastes time.
        if (err instanceof RateLimitError) throw err;
        if (/^Figma 4(?!29)/.test(err.message)) throw err;
        lastError = err;
      }
    }
    throw lastError ?? new Error(`Figma request failed: ${path}`);
  }

  file() {
    return this.#request(`/files/${this.fileKey}`);
  }

  /** Map of imageRef -> download URL for every image fill in the file. */
  imageFills() {
    return this.#request(`/files/${this.fileKey}/images`);
  }

  /**
   * Render nodes to images. Figma rejects very long URLs, so callers should
   * batch ids; `renderBatched` below handles that.
   */
  images(ids, { format = 'svg', scale } = {}) {
    const params = new URLSearchParams({ ids: ids.join(','), format });
    if (scale) params.set('scale', String(scale));
    if (format === 'svg') params.set('svg_include_id', 'false');
    return this.#request(`/images/${this.fileKey}?${params}`);
  }

  /**
   * Renders ids in chunks and merges the resulting id -> url maps. Figma rate limits
   * the render endpoint hard, so batches are small and spaced: pushing 40 ids per call
   * with no pause reliably trips a 429 partway through a 152 frame export.
   */
  async renderBatched(ids, options, { batchSize = 10, delayMs = 1200, onProgress } = {}) {
    const merged = {};
    for (let i = 0; i < ids.length; i += batchSize) {
      if (i > 0 && delayMs) await sleep(delayMs);
      const batch = ids.slice(i, i + batchSize);
      const { images } = await this.images(batch, options);
      Object.assign(merged, images);
      onProgress?.(Math.min(i + batch.length, ids.length), ids.length);
    }
    return merged;
  }
}

/** Depth-first walk over a Figma node tree, parents before children. */
export function walk(node, visit, parent = null, depth = 0) {
  visit(node, parent, depth);
  for (const child of node.children ?? []) walk(child, visit, node, depth + 1);
}

/** Figma stores channels as 0..1 floats. Returns #rrggbb or #rrggbbaa. */
export function toHex({ r, g, b }, alpha = 1) {
  const c = (v) =>
    Math.round(Math.max(0, Math.min(1, v)) * 255)
      .toString(16)
      .padStart(2, '0');
  const base = `#${c(r)}${c(g)}${c(b)}`;
  return alpha >= 1 ? base : `${base}${c(alpha)}`;
}
