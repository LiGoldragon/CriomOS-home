const { app, BrowserWindow, protocol, ipcMain, session } = require("electron");
const { createHash } = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");
const read = (file) => fs.readFileSync(file, "utf8");
const dir = process.env.ELK_GATE_DIR;
const gate = JSON.parse(read(process.env.ELK_GATE));
const settings = JSON.parse(read(process.env.ELK_SETTINGS));
const variants = JSON.parse(read(path.join(dir, "variants.json")));
const fixtures = fs.readdirSync(process.env.ELK_FIXTURES).sort().map((name) => ({
  name, text: read(path.join(process.env.ELK_FIXTURES, name)),
}));
const page = '<!doctype html><html><head><meta charset="utf-8">' +
  '<script src="/native.js"></script><script src="/page.js"></script></head><body></body></html>';
const assets = new Map([
  [gate.pagePath, [page, "text/html"]],
  ["/native.js", [read(process.env.ELK_NATIVE_MERMAID), "text/javascript"]],
  ["/page.js", [read(process.env.ELK_PAGE), "text/javascript"]],
]);
const csp = "default-src 'none'; script-src 'self'; style-src 'unsafe-inline'";
const refused = [];
const bySender = new Map();
const channels = new Set([settings.layoutChannel, ...Object.values(variants).map((entry) => entry.channel)]);
const parts = new Map();
const counts = new Map();

// Instrument the real installed broker at the IPC boundary. No telemetry
// channel or test override ships in the package.
const handle = ipcMain.handle;
ipcMain.handle = function (channel, run) {
  if (!channels.has(channel)) return handle.call(this, channel, run);
  return handle.call(this, channel, async (event, source, mode) => {
    const state = bySender.get(event.sender.id);
    if (state) {
      state.calls++;
      state.active++;
      state.peak = Math.max(state.peak, state.active);
      const index = /%% fixture-card-(\d+)$/.exec(source)?.[1];
      if (index !== undefined) state.order.push(Number(index));
    }
    try {
      const result = await run(event, source, mode);
      if (state) state.outcomes.push(result.kind);
      return result;
    } finally { if (state) state.active--; }
  });
};

app.setPath("userData", path.join(dir, "profile"));
app.on("window-all-closed", () => {});
app.on("web-contents-created", (_event, c) => {
  const part = parts.get(c.session);
  if (!part) return;
  const record = { id: c.id, pid: null, ended: false, reason: null, probe: false, rssKiB: 0 };
  part.workers.push(record);
  c.on("did-finish-load", () => { if (!c.isDestroyed()) record.pid = c.getOSProcessId(); });
  c.on("destroyed", () => { record.ended = true; });
  c.on("render-process-gone", (_e, details) => { record.reason = details.reason; });
  c.on("console-message", (event) => {
    if (event.message === "fixture requests before SVG") record.probe = true;
  });
});

app.whenReady().then(async () => {
  protocol.handle("https", (request) => {
    const url = new URL(request.url);
    const asset = [gate.origin, gate.otherOrigin].includes(url.origin) && assets.get(url.pathname);
    if (!asset) {
      if (url.pathname !== "/favicon.ico") refused.push(url.href);
      return new Response(null, { status: 404 });
    }
    return new Response(asset[0], { headers: { "content-type": asset[1], "content-security-policy": csp } });
  });
  for (const [name, partition] of Object.entries({ released: settings.partition, ...Object.fromEntries(
    Object.entries(variants).map(([key, value]) => [key, value.partition])) })) {
    const isolated = session.fromPartition(partition, { cache: false });
    const state = { workers: [], requestsMadeItThrough: 0 };
    counts.set(name, state);
    parts.set(isolated, state);
    // A refused probe cannot reach even this synthetic endpoint, let alone
    // leave the Nix sandbox. No network dependency or live service is used.
    isolated.protocol.handle("https", () => {
      state.requestsMadeItThrough++;
      return new Response(null, { status: 404 });
    });
  }
  require(process.env.ELK_MAIN);
  for (const name of Object.keys(variants)) require(path.join(dir, name + "-main.js"));

  async function scenario(name, variant, action, origin = gate.origin) {
    console.log("Running " + name);
    const part = counts.get(variant);
    const firstWorker = part?.workers.length ?? 0;
    const state = { calls: 0, active: 0, peak: 0, order: [], outcomes: [] };
    const preload = variant === "released" ? path.join(dir, "shipped", settings.preload) :
      path.join(dir, variant === "native" ? "native-preload.js" : variant + "-preload.js");
    const w = new BrowserWindow({ ...gate.window,
      webPreferences: { preload, sandbox: true, contextIsolation: true },
    });
    const c = w.webContents;
    bySender.set(c.id, state);
    const diagnostic = [], memory = [];
    const dbg = c.debugger;
    if (action === "load" || action === "stock-load") dbg.attach("1.3");
    const sampler = setInterval(() => {
      if (!part) return;
      const metrics = app.getAppMetrics();
      for (const worker of part.workers.slice(firstWorker)) {
        if (!worker.pid || worker.ended) continue;
        const rss = metrics.find((p) => p.pid === worker.pid)?.memory?.workingSetSize ?? 0;
        worker.rssKiB = Math.max(worker.rssKiB, rss);
      }
    }, gate.memorySampleMs);
    async function checkpoint(name) {
      await dbg.sendCommand("HeapProfiler.collectGarbage");
      const heap = await dbg.sendCommand("Runtime.getHeapUsage");
      const dom = await dbg.sendCommand("Memory.getDOMCounters");
      const rss = app.getAppMetrics().find((p) => p.pid === c.getOSProcessId())?.memory?.workingSetSize;
      memory.push({ name, heapBytes: heap.usedSize, ...dom, rssKiB: rss });
    }
    c.on("console-message", (event) => {
      const message = event.message;
      if (message?.startsWith(settings.worldName + ":")) diagnostic.push(message);
      if (message === "fixture-gc:before") void checkpoint("before");
    });
    await w.loadURL(origin + gate.pagePath);
    const bridges = [settings.bridge, settings.layoutBridge];
    const privateWorld = await c.executeJavaScriptInIsolatedWorld(settings.world, [{
      code: JSON.stringify(bridges) + ".map((key)=>typeof globalThis[key])",
    }]);
    const pageWorld = await c.executeJavaScript(JSON.stringify(bridges) + ".map((key)=>typeof globalThis[key])");
    const result = action === "scope" ? { privateWorld, pageWorld, passed: [...privateWorld, ...pageWorld]
      .every((kind) => kind === "undefined") } : await c.executeJavaScript(
      "runGate(" + JSON.stringify({ gate, settings, fixtures, action }) + ")",
    );
    if (action === "corpus") {
      result.isolated = privateWorld.every((kind) => kind === "function") &&
        pageWorld.every((kind) => kind === "undefined");
      result.passed &&= result.isolated;
    }
    if (action === "fallback" || action === "no-source") {
      const picture = (await c.capturePage()).toPNG();
      result.pixels = createHash("sha256").update(picture).digest("hex");
    }
    // Let the fixture's async frame (and its local card references) finish
    // before the second GC measurement.
    if (action === "load" || action === "stock-load") await checkpoint("after");
    if (action === "link" || action === "limits") result.passed &&= state.calls === 0;
    result.diagnostic = diagnostic;
    result.calls = state.calls;
    result.peak = state.peak;
    result.order = state.order;
    result.outcomes = state.outcomes;
    result.workers = part?.workers.slice(firstWorker).map((entry) => ({ ...entry,
      processExited: Number.isInteger(entry.pid) && entry.pid > 0 && !fs.existsSync("/proc/" + entry.pid),
    })) ?? [];
    result.requestsMadeItThrough = part?.requestsMadeItThrough ?? 0;
    result.memory = memory;
    result.chatPid = c.getOSProcessId();
    if (dbg.isAttached()) dbg.detach();
    clearInterval(sampler);
    bySender.delete(c.id);
    w.destroy();
    console.log(name, JSON.stringify({ passed: result.passed, diagnostic, calls: result.calls,
      outcomes: [...new Set(result.outcomes)], rounds: result.rounds, failures: result.rounds ?
        result.cases.filter((item) => !item.passed).map((item) => item.name) : undefined,
      grid: result.grid, batch: result.batch, notices: result.notice, memory,
      processes: action === "stopped" ? result.workers : undefined,
      cancelled: action === "stopped" ? result.cases : undefined }));
    return result;
  }

  const corpus = await scenario("corpus", "released", "corpus");
  const streaming = await scenario("streaming", "released", "streaming");
  const immediate = await scenario("no quiet period", "immediate", "handoff");
  const warm = await scenario("no quiet period, warm view", "immediate", "warm-handoff");
  const stock = await scenario("native drawing", "native", "fallback");
  const failures = {};
  for (const [name, expected] of [["throws", "render failed"], ["unreadable", "unavailable"], ["no-source", "source unavailable"]]) {
    const result = await scenario(name, name === "no-source" ? "released" : name,
      name === "no-source" ? "no-source" : "fallback");
    result.passed &&= result.pixels === stock.pixels &&
      result.diagnostic.some((line) => line.endsWith(": " + expected));
    failures[name] = result;
  }
  const stopped = await scenario("stopped renderers and next jobs", "stuck", "stopped");
  stopped.passed &&= stopped.outcomes.join() === "deadline,drawn,deadline,drawn" &&
    stopped.workers.slice(0, 2).every((w) => w.ended && w.processExited &&
      (w.reason === null || w.reason === "clean-exit")) &&
    stopped.workers.length === 3 && stopped.workers.every((w) => w.pid && w.pid !== stopped.chatPid) &&
    stopped.cases.every((c) => c.gapMs <= gate.maxHeartbeatGapMs);
  const words = await scenario("whole words", "released", "words");
  const wordsNegative = await scenario("word rule absent", "native", "words");
  const limits = await scenario("size limits", "released", "limits");
  const link = await scenario("forbidden link", "released", "link");
  const linkNegative = await scenario("link guard removed", "no-link-filter", "link");
  const scope = await scenario("other origin", "released", "scope", gate.otherOrigin);
  const scopeNegative = await scenario("origin guard removed", "no-origin-filter", "scope", gate.otherOrigin);
  const probes = {};
  for (const mode of ["probe", "probe-network"]) {
    const test = await scenario(mode, mode, "fallback");
    test.passed &&= test.pixels === stock.pixels && test.outcomes.join() === "resource" &&
      test.workers.some((w) => w.probe) && test.requestsMadeItThrough === 0;
    probes[mode] = test;
  }
  const baseline = await scenario("heartbeat and memory, native", "native", "stock-load");
  const load = await scenario("heartbeat and memory, released", "released", "load");
  const fullGrid = await scenario("heartbeat, grid with raised limits", "generous", "generous-load");
  const heartbeat = [load.grid, load.batch, fullGrid.grid].every((r) => r.samples > 0 && r.gapMs <= gate.maxHeartbeatGapMs) &&
    load.grid.gapMs <= baseline.grid.gapMs + gate.maxHeartbeatAddedMs &&
    load.batch.gapMs <= baseline.batch.gapMs + gate.maxHeartbeatAddedMs;
  const [before, after] = load.memory;
  const [nativeBefore, nativeAfter] = baseline.memory;
  const memory = Boolean(before && after && nativeBefore && nativeAfter &&
    before.name === "before" && after.name === "after" && load.attached === 0 &&
    after.heapBytes - before.heapBytes <= gate.maxHeapBytes &&
    (after.nodes - before.nodes) - (nativeAfter.nodes - nativeBefore.nodes) <= gate.maxDomGrowth &&
    (after.jsEventListeners - before.jsEventListeners) -
      (nativeAfter.jsEventListeners - nativeBefore.jsEventListeners) <= gate.maxListenerGrowth &&
    load.workers.length > 0 && load.workers.some((w) => w.rssKiB > 0) &&
    load.workers.every((w) => w.ended && w.processExited && w.rssKiB <= gate.maxWorkerRssKiB));
  const queue = load.queue && load.peak === 1 && load.order[0] === load.batch.first[0] &&
    load.order.length === load.batch.afterScroll.length + load.churn && load.grid.nodes === gate.gridSide ** 2;
  const negative = wordsNegative.cases.every((item) => item.native.cut.length > 0) && !linkNegative.passed && linkNegative.calls > 0 && !scopeNegative.passed &&
    scopeNegative.privateWorld.every((kind) => kind === "function");
  const passed = corpus.passed && streaming.passed && immediate.passed && warm.passed && stock.passed &&
    Object.values(failures).every((result) => result.passed) && stopped.passed && words.passed && limits.passed &&
    link.passed && scope.passed && negative && Object.values(probes).every((r) => r.passed) &&
    baseline.passed && load.passed && fullGrid.passed && heartbeat && memory && queue && refused.length === 0;
  const summary = { passed, heartbeat, memory, queue, negative, failed: {
    guards: !negative, corpus: !corpus.passed, streaming: !streaming.passed, immediate: !immediate.passed, warm: !warm.passed,
    failures: Object.entries(failures).filter(([, r]) => !r.passed).map(([name]) => name),
    stopped: !stopped.passed, words: !words.passed, limits: !limits.passed, link: !link.passed, scope: !scope.passed,
    probes: Object.entries(probes).filter(([, r]) => !r.passed).map(([name]) => name),
    baseline: !baseline.passed, load: !load.passed, fullGrid: !fullGrid.passed, refused,
  } };
  console.log("Summary", JSON.stringify(summary));
  fs.writeFileSync(process.env.ELK_RESULT, JSON.stringify({
    ...summary, corpus, streaming, immediate, warm, stock, failures, stopped, words, wordsNegative, limits, link, scope, linkNegative,
    scopeNegative, probes, baseline, load, fullGrid,
  }, null, 2) + "\n");
  app.exit(passed ? 0 : 1);
}).catch((error) => {
  console.error(error);
  app.exit(2);
});
