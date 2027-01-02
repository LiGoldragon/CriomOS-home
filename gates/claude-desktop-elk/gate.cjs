const { app, BrowserWindow, protocol, ipcMain, session } = require("electron");
const { createHash } = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");
const read = (file) => fs.readFileSync(file, "utf8");
const dir = process.env.ELK_GATE_DIR;
const gate = JSON.parse(read(process.env.ELK_GATE));
const settings = JSON.parse(read(process.env.ELK_SETTINGS));
const firstLooks = JSON.parse(read(process.env.ELK_LOOKS));
const variants = JSON.parse(read(path.join(dir, "variants.json")));
const marks = JSON.parse(fs.readFileSync(process.env.ELK_MARKS, "utf8"));
const fixtures = fs.readdirSync(process.env.ELK_FIXTURES).sort().map((name) => ({
  name, text: read(path.join(process.env.ELK_FIXTURES, name)),
}));
const page = '<!doctype html><html><head><meta charset="utf-8">' +
  '<script src="/native.js"></script><script src="/page.js"></script></head><body></body></html>';
const assets = new Map([
  [gate.pagePath, [page, "text/html"]],
  ["/native.js", [read(process.env.ELK_NATIVE_MERMAID), "text/javascript"]],
  ["/page.js", [read(process.env.ELK_PAGE), "text/javascript"]],
  ["/criomos-elk-frame", ['<!doctype html><script src="/frame.js"></script>', "text/html"]],
  ["/frame.js", [read(process.env.ELK_FRAME), "text/javascript"]],
]);
const csp = "default-src 'none'; script-src 'self'; style-src 'unsafe-inline'; frame-src 'self'";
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

  // Each box is pressed with the mouse; what the page's stand-ins were asked to
  // open, and what was asked of a new window, is all that may have happened.
  async function pressLinks(result, w, windows, popped) {
    const c = w.webContents;
    const page = (code) => c.executeJavaScript(code);
    const pressed = result.links = {};
    async function press(name, point, contents = c, drag = 0) {
      await page("openedFiles.length = spokenLinks.length = 0");
      windows.length = 0;
      const { x, y } = await page("pressPoint(" + point + ")");
      await new Promise((done) => setTimeout(done, 80));
      for (const type of ["mouseMove", "mouseDown", "mouseUp"]) {
        contents.sendInputEvent({ type, x, y, button: "left", clickCount: 1 });
        if (type === "mouseDown" && drag) contents.sendInputEvent({ type: "mouseMove", x: x + drag, y, button: "left", modifiers: ["leftButtonDown"] });
        if (type === "mouseDown" && drag) contents.sendInputEvent({ type: "mouseUp", x: x + drag, y, button: "left", clickCount: 1 });
        if (type === "mouseDown" && drag) break;
      }
      await new Promise((done) => setTimeout(done, gate.looksObservationMs));
      pressed[name] = JSON.stringify([await page("openedFiles"), [...windows], await page("spokenLinks")]);
    }
    for (const [index, name] of ["chat", "pane", "distant", "nowhere"].entries()) for (const box of ["one", "two", "three", "four"]) {
      await press(name + " " + box, index + ",undefined," + JSON.stringify(box));
    }
    for (const [name, part] of [["port file", 0.12], ["window file", 0.37], ["port web", 0.62], ["port other", 0.87]]) {
      await press(name, '"frame",' + part);
      await press("popped " + name, '"popped",' + part, popped[0].webContents);
    }
    await page("expand(0, true); expand(2, false)");
    for (const [index, name, boxes] of [[0, "chat", ["one", "two", "four"]], [2, "distant", ["one", "three"]]]) for (const box of boxes) {
      await press("expanded " + name + " " + box, index + ",undefined," + JSON.stringify(box) + ",true", index ? popped[0].webContents : c);
    }
    await press("expanded and dragged", '0,undefined,"one",true', c, 20);
    await press("state one", '4,undefined,"one"');
    await press("state two", '4,undefined,"two"');
    const before = await page("openedFiles.length = 0; location.href");
    await page("pressByScript()");
    await new Promise((done) => setTimeout(done, gate.looksObservationMs));
    pressed["by a script"] = JSON.stringify([await page("openedFiles"), [], []]);
    const expected = {
      "state one": [[["session", "/home/gate/work/flows/a/one.md"]], [], []],
      "state two": [[], ["https://layout-probe.invalid/two?x=1"], []],
      "chat one": [[["session", "/home/gate/work/flows/a/one.md"]], [], []],
      "chat two": [[], ["https://layout-probe.invalid/two?x=1"], []],
      "chat three": [[["link"]], [], []], "chat four": [[], [], []],
      "pane one": [[["pane", "/home/gate/work/flows/a/spiritual/one.md"]], [], []],
      "pane two": [[], [], []], "pane three": [[], [], []], "pane four": [[], [], []],
      "distant one": [[["distant", "flows/a/one.md"]], [], []],
      "distant two": [[["distant", "/home/gate/work/flows/two.md"]], [], []],
      "distant three": [[], [], []], "distant four": [[], [], []],
      "nowhere one": [[], [], []],
      "nowhere two": [[], [], []], "nowhere three": [[], [], []], "nowhere four": [[], [], []],
      "port file": [[["session", "/home/gate/work/flows/b/seven.md"]], [], []],
      "window file": [[["session", "/home/gate/work/flows/b/seven.md"]], [], []],
      "port web": [[], [], ["https://layout-probe.invalid/eight"]],
      "port other": [[], [], [gate.origin + "/b/nine.md"]],
      "popped port file": [[["distant", "flows/b/seven.md"]], [], []],
      "popped window file": [[["distant", "flows/b/seven.md"]], [], []],
      "popped port web": [[], [], ["https://layout-probe.invalid/eight"]],
      "popped port other": [[], [], [gate.origin + "/b/nine.md"]],
      "expanded chat one": [[["session", "/home/gate/work/flows/a/one.md"], ["key", "Escape"]], [], []],
      "expanded chat two": [[], ["https://layout-probe.invalid/two?x=1"], []], "expanded chat four": [[], [], []],
      "expanded distant one": [[["distant", "flows/a/one.md"]], [], []], "expanded distant three": [[], [], []],
      "expanded and dragged": [[], [], []],
      "by a script": [[], [], []],
    };
    // What became of each is written, also of what was left alone.
    const trace = fs.readFileSync(path.join(app.getPath("appData"), settings.links.trace), "utf8");
    result.untraced = ["listens, in a window of its own", "preview: opened flows/b/seven.md by " + settings.links.opener,
      "opened flows/a/one.md by " + settings.links.opener + ", from the expanded view, beside the chat",
      "chart: ../outside.md left plain: outside the folder", "chart: flows/a/one.md left plain: no " + settings.links.opener,
      "/b/nine.md left to Claude: the page names no such file"].filter((words) => !trace.includes(words));
    result.wrong = Object.keys(expected).filter((name) => pressed[name] !== JSON.stringify(expected[name]));
    console.log("LINK", JSON.stringify({ shown: result.shown, drawn: result.drawn, outlines: result.outlines, round: result.round,
      cut: result.cut, apart: result.apart, circles: result.circles, wrong: result.wrong.map((name) => [name, pressed[name]]), untraced: result.untraced }));
    fs.writeFileSync(path.join(process.env.ELK_PICTURES, "links.png"), (await c.capturePage()).toPNG());
    for (const window of popped) window.destroy();
    result.passed &&= !result.wrong.length && !result.untraced.length && await page("location.href") === before;
  }

  // The user's file is changed as the app runs, in each way a file is changed.
  async function changeLooks(result, page) {
    const file = path.join(app.getPath("appData"), settings.looks.file);
    const refusal = path.join(path.dirname(file), settings.looks.refused);
    const rgb = (hex) => "rgb(" + hex.match(/[0-9a-f]{2}/gi).map((part) => parseInt(part, 16)).join(", ") + ")";
    const shows = (cards, looks) => cards.filter(({ kind }) => !kind.startsWith("no class")).every((card) =>
      ["subject", "added"].every((name) => !looks[name] || (card[name] && card[name][0] === rgb(looks[name].fill[card.mode]) &&
        card[name][1] === rgb(looks[name].stroke[card.mode]) && card[name][3] === rgb(looks[name].color[card.mode]))));
    const look = (light, dark) => ({ fill: { light, dark }, stroke: { light: dark, dark: light }, "stroke-width": "3px",
      color: { light: "#010203", dark: "#fdfeff" } });
    const first = await page("readClasses()");
    const steps = result.steps = { first: JSON.stringify(JSON.parse(read(file))) === JSON.stringify(firstLooks) && shows(first, firstLooks) };
    const settled = async (test) => {
      const end = Date.now() + gate.chartObservationMs;
      let cards;
      do { cards = await page("readClasses()"); } while (!test(cards) && Date.now() < end);
      return test(cards) ? cards : null;
    };
    const pause = () => new Promise((done) => setTimeout(done, gate.looksObservationMs));
    const two = { ...firstLooks, subject: look("#123456", "#abcdef"), added: look("#0a5c36", "#c8f7dc") };
    const at = performance.now();
    fs.writeFileSync(file, JSON.stringify(two));
    const second = await settled((cards) => shows(cards, two));
    result.changedMs = Math.round(performance.now() - at);
    steps.written = Boolean(second);
    steps.enlarged = shows(await page("readEnlarged()"), two);
    steps.sameDrawing = Boolean(second) && second.every((card, i) => card.boxes === first[i].boxes && card.markup === first[i].markup);
    steps.classlessSame = Boolean(second) && second.every((card, i) => !card.kind.startsWith("no class") || card.all === first[i].all);
    const refusals = [];
    for (const wrong of ['{ "subject": ', '{ "subject": { "font-family": "monospace" } }', '{ "subject": { "fill": "url(https://x.invalid/)" } }',
      '{ "node": { "fill": "#ff0000" } }', '{ "subject": { "fill": { "light": "#ff0000" } } }']) {
      fs.writeFileSync(file, wrong);
      await pause();
      refusals.push(shows(await page("readClasses()"), two) && fs.existsSync(refusal) && read(refusal).trim());
    }
    result.refusals = refusals;
    steps.refused = refusals.every(Boolean);
    fs.rmSync(file);
    await pause();
    steps.removed = shows(await page("readClasses()"), two);
    const three = { added: look("#402060", "#e0c0ff"), subject: look("#553311", "#ffddbb") };
    fs.writeFileSync(file + ".new", JSON.stringify(three));
    fs.renameSync(file + ".new", file);
    steps.replaced = Boolean(await settled((cards) => shows(cards, three))) && !fs.existsSync(refusal);
    const elsewhere = path.join(dir, "elsewhere"), linked = path.join(elsewhere, "looks.json");
    fs.mkdirSync(elsewhere);
    fs.writeFileSync(linked, JSON.stringify(two));
    fs.rmSync(file);
    fs.symlinkSync(linked, file);
    steps.linked = Boolean(await settled((cards) => shows(cards, two)));
    fs.writeFileSync(linked, JSON.stringify(three));
    steps.linkedChanged = Boolean(await settled((cards) => shows(cards, three)));
    // The next start, with a file that cannot be read: the last good looks.
    fs.writeFileSync(linked, "broken");
    await pause();
    const again = require(process.env.ELK_LOOKS_READER)(
      settings, app.getPath("appData"), process.env.ELK_LOOKS, () => {});
    steps.nextStart = again.css.includes("#402060");
    fs.rmSync(path.dirname(file), { recursive: true });
    await pause();
    steps.directoryGone = shows(await page("readClasses()"), three) && read(file) === JSON.stringify(three);
    fs.writeFileSync(file, JSON.stringify(firstLooks));
    steps.restored = Boolean(await settled((cards) => shows(cards, firstLooks)));
    result.passed &&= Object.values(steps).every(Boolean);
  }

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
    const asked = [], popped = [];
    if (action === "link") {
      c.setWindowOpenHandler(({ url, frameName }) => {
        if (url === gate.popout.blank && frameName === gate.popout.thread) {
          return { action: "allow", overrideBrowserWindowOptions: { ...gate.window, webPreferences: { preload, sandbox: true, contextIsolation: true } } };
        }
        asked.push(url);
        return { action: "deny" };
      });
      c.on("did-create-window", (child) => popped.push(child));
    }
    await w.loadURL(origin + gate.pagePath);
    const bridges = [settings.bridge, settings.layoutBridge, settings.links.bridge];
    const privateWorld = await c.executeJavaScriptInIsolatedWorld(settings.world, [{
      code: JSON.stringify(bridges) + ".map((key)=>typeof globalThis[key])",
    }]);
    const pageWorld = await c.executeJavaScript(JSON.stringify(bridges) + ".map((key)=>typeof globalThis[key])");
    const result = action === "scope" ? { privateWorld, pageWorld, passed: [...privateWorld, ...pageWorld]
      .every((kind) => kind === "undefined") } : await c.executeJavaScript(
      "runGate(" + JSON.stringify({ gate, settings, fixtures, action, looks: firstLooks, marks }) + ")",
    );
    if (action === "corpus") {
      result.isolated = privateWorld.every((kind) => kind === "function") &&
        pageWorld.every((kind) => kind === "undefined");
      result.passed &&= result.isolated;
    }
    if (action === "link") await pressLinks(result, w, asked, popped);
    if (action === "looks") await changeLooks(result, (code) => c.executeJavaScript(code));
    if (action === "fallback" || action === "no-source") {
      const picture = (await c.capturePage()).toPNG();
      result.pixels = createHash("sha256").update(picture).digest("hex");
    }
    // Let the fixture's async frame (and its local card references) finish
    // before the second GC measurement.
    if (action === "load" || action === "stock-load") await checkpoint("after");
    if (action === "limits") result.passed &&= state.calls === 0;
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
  const looks = await scenario("looks of the classes", "released", "looks");
  console.log("Looks", JSON.stringify({ steps: looks.steps, changedMs: looks.changedMs, refusals: looks.refusals }));
  const marked = await scenario("classes by name", "released", "marks");
  console.log("Marks", JSON.stringify({ wrong: marked.wrong, shown: marked.shown, length: marked.length, crosses: marked.crosses }));
  const wordsNegative = await scenario("word rule absent", "native", "words");
  const limits = await scenario("size limits", "released", "limits");
  const link = await scenario("links of the boxes", "released", "link");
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
  const negative = wordsNegative.cases.every((item) => item.native.cut.length > 0) && !scopeNegative.passed &&
    scopeNegative.privateWorld.every((kind) => kind === "function");
  const passed = corpus.passed && streaming.passed && immediate.passed && warm.passed && stock.passed &&
    Object.values(failures).every((result) => result.passed) && stopped.passed && words.passed && looks.passed && marked.passed && limits.passed &&
    link.passed && scope.passed && negative && Object.values(probes).every((r) => r.passed) &&
    baseline.passed && load.passed && fullGrid.passed && heartbeat && memory && queue && refused.length === 0;
  const summary = { passed, heartbeat, memory, queue, negative, failed: {
    guards: !negative, corpus: !corpus.passed, streaming: !streaming.passed, immediate: !immediate.passed, warm: !warm.passed,
    failures: Object.entries(failures).filter(([, r]) => !r.passed).map(([name]) => name),
    stopped: !stopped.passed, words: !words.passed, looks: !looks.passed, marked: !marked.passed, limits: !limits.passed, link: !link.passed, scope: !scope.passed,
    probes: Object.entries(probes).filter(([, r]) => !r.passed).map(([name]) => name),
    baseline: !baseline.passed, load: !load.passed, fullGrid: !fullGrid.passed, refused,
  } };
  console.log("Summary", JSON.stringify(summary));
  fs.writeFileSync(process.env.ELK_RESULT, JSON.stringify({
    ...summary, corpus, streaming, immediate, warm, stock, failures, stopped, words, looks, marked, wordsNegative, limits, link, scope,
    scopeNegative, probes, baseline, load, fullGrid,
  }, null, 2) + "\n");
  app.exit(passed ? 0 : 1);
}).catch((error) => {
  console.error(error);
  app.exit(2);
});
