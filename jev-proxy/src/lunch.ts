/**
 * Pure request/response logic for the eating check (2026-12-02; route still /lunch): is Dave
 * eating anything, from one small JPEG of his desk camera. Free of Worker APIs, like
 * classify.ts; src/index.ts is the shell.
 *
 * Jev reads images (1.13+) when the request carries `TypeSafe-Danger-Zone-Images: true`, with the
 * image in a top-level `assets` map and referenced from `state` by a placeholder. Jev takes
 * 280-1568 px a side, but the proxy accepts only what the app sends: a short side of exactly
 * 280 px and a long side of at most 700 (2026-12-02 fix wave), because the endpoint is open and
 * every photo it forwards is paid for on Dave's key.
 */

export const LUNCH_QUESTION_ID = "eating" as const;

/** Jev's per-side image limits (docs.typesafe.ai/images.md). */
export const MIN_SIDE = 280;
export const MAX_SIDE = 1568;

/** What the app sends, inside Jev's limits: the short side exactly 280 px (LunchPhoto.shortSide)
 *  and the long side at most 700, which a camera frame's 4:3 (373) or 16:9 (498) stays under. */
export const SHORT_SIDE = MIN_SIDE;
export const MAX_LONG_SIDE = 700;

/** The placeholder `state` uses for the photo; `assets` is keyed by the same string. */
const PHOTO_REF = "<<desk_camera_photo>>";

export type LunchBody = { ok: true; imageBase64: string } | { ok: false; error: string };

/** Shape only: a non-empty bare base64 string. Whether it is a JPEG of a fit size is `checkLunchImage`. */
export function parseLunchBody(raw: unknown): LunchBody {
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
    return { ok: false, error: "body must be a JSON object" };
  }
  const v = (raw as Record<string, unknown>).image_base64;
  if (typeof v !== "string" || v.length === 0) return { ok: false, error: "image_base64 must be a string" };
  if (v.startsWith("data:")) return { ok: false, error: "image_base64 must not have a data: prefix" };
  if (!/^[A-Za-z0-9+/]+={0,2}$/.test(v)) return { ok: false, error: "image_base64 was not base64" };
  return { ok: true, imageBase64: v };
}

/** Width and height from the first SOF marker, or null if this isn't a JPEG or is cut short. */
export function jpegSize(bytes: Uint8Array): { width: number; height: number } | null {
  if (bytes.length < 4 || bytes[0] !== 0xff || bytes[1] !== 0xd8) return null;
  let i = 2;
  while (i + 4 <= bytes.length) {
    if (bytes[i] !== 0xff) return null;
    const marker = bytes[i + 1];
    if (marker === 0xff) { i += 1; continue; } // fill byte
    if (marker === 0xd9 || marker === 0xda) return null; // end / scan before any frame header
    if (marker === 0x01 || (marker >= 0xd0 && marker <= 0xd8)) { i += 2; continue; } // no length
    const length = (bytes[i + 2] << 8) | bytes[i + 3];
    const isSOF = marker >= 0xc0 && marker <= 0xcf && marker !== 0xc4 && marker !== 0xc8 && marker !== 0xcc;
    if (isSOF) {
      if (i + 9 > bytes.length) return null;
      return {
        height: (bytes[i + 5] << 8) | bytes[i + 6],
        width: (bytes[i + 7] << 8) | bytes[i + 8],
      };
    }
    if (length < 2) return null;
    i += 2 + length;
  }
  return null;
}

/** null if the image is a JPEG of the app's size; otherwise the reason. */
export function checkLunchImage(imageBase64: string): string | null {
  let bytes: Uint8Array;
  try {
    bytes = Uint8Array.from(atob(imageBase64), (c) => c.charCodeAt(0));
  } catch {
    return "image_base64 was not base64";
  }
  const size = jpegSize(bytes);
  if (!size) return "image was not a JPEG";
  const short = Math.min(size.width, size.height), long = Math.max(size.width, size.height);
  if (short !== SHORT_SIDE || long > MAX_LONG_SIDE) {
    return `image must be ${SHORT_SIDE} px on its short side and at most ${MAX_LONG_SIDE} on its long side`;
  }
  return null;
}

export interface LunchRequest {
  state: Record<string, string>;
  assets: Record<string, { type: "image"; format: "jpeg"; data_base64: string }>;
  model: string;
  questions: Record<string, { type: "noul"; instructions: string }>;
}

export function buildLunchRequest(imageBase64: string): LunchRequest {
  return {
    state: { desk_camera_photo: PHOTO_REF },
    assets: { [PHOTO_REF]: { type: "image", format: "jpeg", data_base64: imageBase64 } },
    model: "jev-latest", // same as /classify; Jev 1.14 reads images
    questions: {
      [LUNCH_QUESTION_ID]: {
        type: "noul",
        instructions:
          "Is the person in this photo eating right now? The photo is `desk_camera_photo`. Eating anything counts: a meal, a bowl of muesli, a snack. Yes only if they are visibly eating or about to take a bite of food; a drink, a gesture, or an empty desk is no.",
      },
    },
  };
}

/** The Noul probability (0…1) that he is eating, or null when the answer isn't one. */
export function mapLunchAnswer(json: unknown): number | null {
  if (typeof json !== "object" || json === null) return null;
  const answer = (json as Record<string, any>).answers?.[LUNCH_QUESTION_ID];
  if (!answer || answer.type !== "noul") return null;
  const p = answer.noul;
  return typeof p === "number" && Number.isFinite(p) && p >= 0 && p <= 1 ? p : null;
}
