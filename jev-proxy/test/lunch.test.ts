import { afterEach, describe, expect, it, vi } from "vitest";
import worker from "../src/index";
import {
  buildLunchRequest,
  checkLunchImage,
  jpegSize,
  mapLunchAnswer,
  parseLunchBody,
} from "../src/lunch";

const KEY = "sk-typesafe-secret-value-0001";
const env = { TYPESAFE_KEY: KEY } as any;

/** A minimal structurally valid JPEG (SOI, APP0, SOF0 or SOF2, EOI) of the given size. */
function tinyJpeg(width: number, height: number, sof = 0xc0): Uint8Array {
  const app0 = [0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0, 1, 1, 0, 0, 1, 0, 1, 0, 0];
  const sofSeg = [
    0xff, sof, 0x00, 0x11, 0x08,
    height >> 8, height & 0xff, width >> 8, width & 0xff,
    0x03, 1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1,
  ];
  return Uint8Array.from([0xff, 0xd8, ...app0, ...sofSeg, 0xff, 0xd9]);
}
const b64 = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes));
const goodImage = () => b64(tinyJpeg(280, 373));

const post = (body: unknown) =>
  new Request("https://proxy.example/lunch", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });

const upstreamOK = (noul = 0.83) =>
  vi.fn(async (_url: any, _init?: any) =>
    new Response(
      JSON.stringify({
        model: "jev-1.14.0",
        answers: { eating: { type: "noul", noul } },
        usage: { input_tokens: 400, output_tokens: 5 },
      }),
      { status: 200, headers: { "content-type": "application/json", "x-typesafe-request-id": "req_l1" } },
    ),
  );

afterEach(() => vi.unstubAllGlobals());

describe("parseLunchBody", () => {
  it("accepts a base64 string", () => {
    expect(parseLunchBody({ image_base64: "AAAA" })).toEqual({ ok: true, imageBase64: "AAAA" });
  });
  it("rejects non-objects, missing, empty, data: prefixed and non-base64", () => {
    for (const bad of [null, [], "x", {}, { image_base64: 3 }, { image_base64: "" },
      { image_base64: "data:image/jpeg;base64,AAAA" }, { image_base64: "not base64!!" }]) {
      expect(parseLunchBody(bad).ok).toBe(false);
    }
  });
});

describe("jpegSize", () => {
  it("reads SOF0 and SOF2", () => {
    expect(jpegSize(tinyJpeg(280, 373))).toEqual({ width: 280, height: 373 });
    expect(jpegSize(tinyJpeg(1568, 300, 0xc2))).toEqual({ width: 1568, height: 300 });
  });
  it("returns null for non-JPEG or truncated data", () => {
    expect(jpegSize(Uint8Array.from([0x89, 0x50, 0x4e, 0x47]))).toBeNull();
    expect(jpegSize(tinyJpeg(280, 280).slice(0, 12))).toBeNull();
    expect(jpegSize(new Uint8Array())).toBeNull();
  });
});

describe("checkLunchImage", () => {
  /// Only what the app sends (2026-12-02 fix wave): its short side is exactly 280 px and a camera
  /// frame's long side is at most 16:9's 498, so a 700 px cap leaves room without letting the
  /// open endpoint forward arbitrary photos to Jev on Dave's key.
  it("accepts a short side of exactly 280 px and a long side up to 700 px, either way round", () => {
    for (const [w, h] of [[280, 280], [280, 373], [373, 280], [280, 498], [280, 700], [700, 280]]) {
      expect(checkLunchImage(b64(tinyJpeg(w, h))), `${w}x${h}`).toBeNull();
    }
  });

  it("rejects any other short side, a long side over 700 px, and Jev's old outer limits", () => {
    for (const [w, h] of [[279, 400], [281, 400], [300, 300], [400, 300], [280, 701], [701, 280],
                          [280, 1568], [1568, 1568], [400, 1569]]) {
      expect(checkLunchImage(b64(tinyJpeg(w, h))), `${w}x${h}`).not.toBeNull();
    }
    expect(checkLunchImage("iVBORw0KGgo=")).not.toBeNull();
  });
});

describe("buildLunchRequest", () => {
  const req = buildLunchRequest("QUJD") as any;
  it("has one Noul question asking whether he is eating anything", () => {
    expect(Object.keys(req.questions)).toHaveLength(1);
    const q = req.questions.eating;
    expect(q.type).toBe("noul");
    expect(q.instructions.startsWith("Is the person in this photo eating right now?")).toBe(true);
    expect(q.instructions).toContain("a bowl of muesli");
    expect(q.instructions).not.toMatch(/meal right now|lunch/i);
  });
  it("references the image from state and sends it in assets", () => {
    const ref = Object.values(req.state)[0] as string;
    expect(req.assets[ref]).toEqual({ type: "image", format: "jpeg", data_base64: "QUJD" });
    expect(Object.keys(req.assets)).toHaveLength(1);
    expect(req.model).toBe("jev-latest");
  });
});

describe("mapLunchAnswer", () => {
  it("reads the Noul probability", () => {
    expect(mapLunchAnswer({ answers: { eating: { type: "noul", noul: 0.7 } } })).toBe(0.7);
  });
  it("is null for anything else", () => {
    for (const bad of [null, {}, { answers: { eating: { type: "choice" } } },
      { answers: { eating: { type: "noul", noul: 1.5 } } }, { answers: { eating: { type: "noul", noul: "x" } } }]) {
      expect(mapLunchAnswer(bad)).toBeNull();
    }
  });
});

describe("POST /lunch", () => {
  it("forwards with the images header and bearer key, replies {eating}", async () => {
    const f = upstreamOK();
    vi.stubGlobal("fetch", f);
    const r = await worker.fetch(post({ image_base64: goodImage() }), env);
    expect(r.status).toBe(200);
    expect(await r.json()).toEqual({ eating: 0.83 });
    const [url, init] = f.mock.calls[0];
    expect(url).toBe("https://api.typesafe.ai/v1/systemone");
    expect(init.headers.Authorization).toBe(`Bearer ${KEY}`);
    expect(init.headers["TypeSafe-Danger-Zone-Images"]).toBe("true");
    expect(JSON.parse(init.body).assets).toBeDefined();
  });

  it("503 with no key and no upstream call", async () => {
    const f = upstreamOK();
    vi.stubGlobal("fetch", f);
    const r = await worker.fetch(post({ image_base64: goodImage() }), {} as any);
    expect(r.status).toBe(503);
    expect(f).not.toHaveBeenCalled();
  });

  it("rate limits before reading the body", async () => {
    const f = upstreamOK();
    vi.stubGlobal("fetch", f);
    const limiter = { limit: vi.fn(async () => ({ success: false })) };
    const request = post({ image_base64: goodImage() });
    const r = await worker.fetch(request, { ...env, LUNCH_RATE_LIMITER: limiter });
    expect(r.status).toBe(429);
    expect(r.headers.get("retry-after")).toBe("60");
    expect(request.bodyUsed).toBe(false);
    expect(f).not.toHaveBeenCalled();
  });

  /// /lunch has its own limiter (6 a minute; the app sends one photo per 10 minutes), so photos
  /// can't spend /classify's 30 a minute and a /classify flood can't block the eating check.
  it("uses its own limiter, never /classify's", async () => {
    vi.stubGlobal("fetch", upstreamOK());
    const lunchLimiter = { limit: vi.fn(async () => ({ success: true })) };
    const classifyLimiter = { limit: vi.fn(async () => ({ success: false })) };
    const r = await worker.fetch(
      new Request("https://proxy.example/lunch", {
        method: "POST",
        headers: { "content-type": "application/json", "cf-connecting-ip": "203.0.113.9" },
        body: JSON.stringify({ image_base64: goodImage() }),
      }),
      { ...env, RATE_LIMITER: classifyLimiter, LUNCH_RATE_LIMITER: lunchLimiter },
    );
    expect(r.status).toBe(200);
    expect(lunchLimiter.limit).toHaveBeenCalledWith({ key: "203.0.113.9" });
    expect(classifyLimiter.limit).not.toHaveBeenCalled();
  });

  it("/classify doesn't spend the eating check's limit", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => new Response("{}", { status: 200 })));
    const lunchLimiter = { limit: vi.fn(async () => ({ success: false })) };
    const classifyLimiter = { limit: vi.fn(async () => ({ success: false })) };
    const r = await worker.fetch(
      new Request("https://proxy.example/classify", { method: "POST", body: "{}" }),
      { ...env, RATE_LIMITER: classifyLimiter, LUNCH_RATE_LIMITER: lunchLimiter },
    );
    expect(r.status).toBe(429);
    expect(classifyLimiter.limit).toHaveBeenCalledOnce();
    expect(lunchLimiter.limit).not.toHaveBeenCalled();
  });

  it("413 over 256 KiB, 400 for bad JSON, bad body, non-JPEG and bad sizes; no upstream call", async () => {
    const f = upstreamOK();
    vi.stubGlobal("fetch", f);
    const big = (await worker.fetch(post({ image_base64: "A".repeat(256 * 1024) }), env)).status;
    expect(big).toBe(413);
    expect((await worker.fetch(post("{nope"), env)).status).toBe(400);
    expect((await worker.fetch(post({}), env)).status).toBe(400);
    expect((await worker.fetch(post({ image_base64: "iVBORw0KGgo=" }), env)).status).toBe(400);
    expect((await worker.fetch(post({ image_base64: b64(tinyJpeg(100, 100)) }), env)).status).toBe(400);
    expect((await worker.fetch(post({ image_base64: b64(tinyJpeg(2000, 400)) }), env)).status).toBe(400);
    expect((await worker.fetch(post({ image_base64: b64(tinyJpeg(1568, 1568)) }), env)).status).toBe(400);
    expect((await worker.fetch(post({ image_base64: b64(tinyJpeg(280, 701)) }), env)).status).toBe(400);
    expect(f).not.toHaveBeenCalled();
  });

  it("passes 429 and 529 through", async () => {
    for (const status of [429, 529]) {
      vi.stubGlobal("fetch", vi.fn(async () => new Response("{}", { status })));
      const r = await worker.fetch(post({ image_base64: goodImage() }), env);
      expect(r.status).toBe(status);
    }
  });

  it("502 on an unusable upstream answer", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => new Response(JSON.stringify({ answers: {} }), { status: 200 })));
    expect((await worker.fetch(post({ image_base64: goodImage() }), env)).status).toBe(502);
  });

  it("never logs the photo or the key", async () => {
    const spies = (["log", "info", "warn", "error", "debug"] as const).map((m) => vi.spyOn(console, m));
    vi.stubGlobal("fetch", vi.fn(async () => new Response("boom " + goodImage(), { status: 500 })));
    const image = goodImage();
    await worker.fetch(post({ image_base64: image }), env);
    const logged = JSON.stringify(spies.flatMap((s) => s.mock.calls));
    expect(logged).not.toContain(image);
    expect(logged).not.toContain(KEY);
    spies.forEach((s) => s.mockRestore());
  });
});
