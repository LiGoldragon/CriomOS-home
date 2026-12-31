const { app, BrowserWindow, ipcMain, protocol } = require("electron");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { once } = require("node:events");
const read = (file) => fs.readFileSync(file, "utf8");
const dir = process.env.ELK_GATE_DIR;
const gate = JSON.parse(read(process.env.ELK_GATE));
const settings = JSON.parse(read(process.env.ELK_SETTINGS));
const config = gate.popout;
const phase = process.env.ELK_POPOUT_PHASE;
const archiveDir = path.join(dir, "shipped");
const preload = path.join(archiveDir, settings.preload);
const fixtures = fs.readdirSync(process.env.ELK_FIXTURES).sort().slice(0, 2)
  .map((name) => ({ name, text: read(path.join(process.env.ELK_FIXTURES, name)) }));
const front = [
  read(process.env.ELK_NATIVE_MERMAID), read(process.env.ELK_PAGE),
];
const record = path.join(dir, "detached-thread.json");
const blank = settings.detachedUrl ?? config.blank;
const calls = [];
const births = new Map();
const contentionChannel = phase === "create" ?
  JSON.parse(read(path.join(dir, "variants.json"))).contention.channel : null;
const handle = ipcMain.handle;
ipcMain.handle = function (channel, run) {
  if (channel !== settings.layoutChannel && channel !== contentionChannel) return handle.call(this, channel, run);
  return handle.call(this, channel, async (event, source, mode) => {
    const owner = event.sender.opener;
    const birth = births.get(event.sender.id) ?? null;
    const call = {
      channel, id: event.sender.id, before: performance.now(), url: event.senderFrame?.url, origin: event.senderFrame?.origin,
      isMain: event.senderFrame === event.sender.mainFrame, openerUrl: owner?.url ?? null,
      openerOrigin: owner?.origin ?? null, openerIsMain: !!owner && owner === owner.top, birth,
    };
    calls.push(call);
    try {
      const result = await run(event, source, mode);
      call.outcome = result.kind;
      call.after = performance.now();
      return result;
    } catch (error) {
      call.error = String(error);
      throw error;
    }
  });
};

app.setPath("userData", path.join(dir, "popout-profile"));
app.whenReady().then(async () => {
  assert.ok(["baseline", "create", "restore"].includes(phase));
  require(process.env.ELK_MAIN);
  protocol.handle("https", ({ url }) => {
    const address = new URL(url);
    if (![gate.origin, gate.otherOrigin].includes(address.origin) ||
        ![gate.pagePath, config.directPath].includes(address.pathname)) return new Response(null, { status: 404 });
    return new Response("<!doctype html><title>Offline ELK trial</title>", {
      headers: { "content-type": "text/html" },
    });
  });
  protocol.handle("http", () => new Response(null, { status: 404 }));
  const win = (preferences = {}) => new BrowserWindow({ ...gate.window,
    webPreferences: { preload, sandbox: true, contextIsolation: true, backgroundThrottling: false, ...preferences },
  });
  const url = gate.origin + gate.pagePath;
  const owner = win();
  const { setupWindowManager } = require(path.join(archiveDir, config.manager));
  // Stand in for the full app's host binding, not for vendor registration IPC.
  globalThis.__electronWindowAnswersSender = (event) => event.sender === owner.webContents &&
    event.senderFrame === owner.webContents.mainFrame && event.senderFrame.origin === gate.origin;
  const manager = setupWindowManager({
    allowedOrigins: [gate.origin],
    defaultWindowOptions: () => ({ webPreferences: { preload, backgroundThrottling: false } }),
  });
  manager.setupForWindow(owner);
  const thread = phase === "restore" ? JSON.parse(read(record)) : { title: config.thread, creator: process.pid };
  if (phase === "restore") assert.notEqual(thread.creator, process.pid);
  await owner.loadURL(url);

  async function installContents(c) {
    for (const script of front) await c.executeJavaScript(script + "\n;void 0");
  }
  async function chart(c, index, action) {
    return c.executeJavaScript("runGate(" + JSON.stringify({
      gate, settings, fixtures: [{ ...fixtures[index], name: "chart-1.mmd" }], action,
    }) + ")");
  }
  async function openDetached(parent, name) {
    parent.webContents.once("did-create-window", (w, details) => {
      const target = w.webContents;
      const opener = target.opener;
      births.set(target.id, {
        url: details.url, origin: target.mainFrame.origin, frameUrl: target.mainFrame.url,
        openerUrl: opener?.url, openerOrigin: opener?.origin,
        openerIsMain: opener === parent.webContents.mainFrame,
      });
    });
    const created = once(parent.webContents, "did-create-window");
    await parent.webContents.executeJavaScript(`(async () => {
      const name = ${JSON.stringify(name)};
      const manager = window.electron_window.WindowManager;
      if (!await manager.RegisterWindow(name, { showOnCreate: true, width: ${gate.window.width},
          height: ${gate.window.height} })) throw new Error("Vendor registration denied");
      if (!window.open(${JSON.stringify(blank)}, name)) throw new Error("Vendor window did not open");
    })()`);
    const [child, details] = await created;
    assert.ok(manager.owns(child));
    assert.equal(details.url, blank);
    assert.ok(births.get(child.webContents.id).openerIsMain);
    return child;
  }

  // The old package must draw directly, while its *own shipped* unchanged
  // suffix leaves the same chart native when the vendor opens a detached view.
  await installContents(owner.webContents);
  const direct = await chart(owner.webContents, 0, "handoff");
  assert.ok(direct.passed, JSON.stringify(direct));
  const child = await openDetached(owner, thread.title);
  const c = child.webContents, childId = c.id, rendererPid = c.getOSProcessId();
  const identity = await c.executeJavaScript("({ href: location.href, urlOrigin: location.origin, " +
    "origin: window.origin, opener: !!window.opener, name: window.name })");
  assert.deepEqual(identity, { href: blank, urlOrigin: "null", origin: gate.origin,
    opener: true, name: thread.title });
  const vendorPreload = await c.executeJavaScript("({ doctype: document.doctype?.name, " +
    "mark: performance.getEntriesByName('desktop:preload_setup_start').length })");
  assert.equal(vendorPreload.doctype, "html");
  assert.ok(vendorPreload.mark > 0);
  assert.equal(c.opener, null, "vendor should have severed the native opener");
  await installContents(c);
  const detached = await chart(c, 0, phase === "baseline" ? "fallback" : "handoff");
  assert.ok(detached.passed, JSON.stringify({ detached, calls }));
  let later = null;
  if (phase === "baseline") {
    assert.deepEqual(calls.filter(({ id }) => id === childId), []);
  } else {
    if (phase === "create") {
      // Let the offline idle worker retire; append a distinct chart without
      // replacing either the original chart or the detached renderer.
      await new Promise((done) => setTimeout(done, settings.workerIdleMs + gate.checkpointMs));
      later = await chart(c, 1, "handoff");
      assert.ok(later.passed, JSON.stringify({ later, calls }));
      assert.equal(c.id, childId);
      assert.equal(c.getOSProcessId(), rendererPid);
      assert.equal(await c.executeJavaScript(`[...document.querySelectorAll(${JSON.stringify(settings.hostSelector)})]
        .filter(host => host.shadowRoot?.querySelector(${JSON.stringify("svg[" + settings.marker + "]")})).length`), 2);
      fs.writeFileSync(record, JSON.stringify(thread));
    }
    const accepted = calls.filter(({ id }) => id === childId);
    assert.equal(accepted.filter(({ outcome }) => outcome === "drawn").length, phase === "create" ? 2 : 1);
    assert.ok(accepted.every(({ url, origin, isMain, openerUrl, birth }) =>
      (url === blank || url === "") && origin === gate.origin && isMain && openerUrl === null &&
        birth?.url === blank && birth.origin === gate.origin && birth.openerIsMain &&
        birth.openerUrl === gate.origin + gate.pagePath && birth.openerOrigin === gate.origin));
  }

  const boundary = {};
  if (phase === "create") {
    const standalone = win();
    await standalone.loadURL(gate.origin + config.directPath);
    await installContents(standalone.webContents);
    boundary.direct = await chart(standalone.webContents, 0, "handoff");
    assert.ok(boundary.direct.passed);
    standalone.destroy();

    require(path.join(dir, "contention-main.js"));
    const contentionPreload = path.join(dir, "contention-preload.js");
    const contenders = [win({ preload: contentionPreload }), win({ preload: contentionPreload })];
    for (const w of contenders) {
      await w.loadURL(url);
      await installContents(w.webContents);
    }
    const concurrent = await Promise.all(contenders.map((w, index) => chart(w.webContents, index, "handoff")));
    assert.ok(concurrent.every(({ passed }) => passed), JSON.stringify({ concurrent, calls }));
    const competing = calls.filter(({ channel }) => channel === contentionChannel);
    assert.equal(competing.length, contenders.length, JSON.stringify(competing));
    assert.ok(competing.every(({ outcome }) => outcome === "drawn"));
    assert.notEqual(competing[0].id, competing[1].id);
    assert.ok(competing[1].before < competing[0].after, "requests did not overlap");
    boundary.contention = competing;
    contenders.forEach((w) => w.destroy());

    // On a test-only copy, submit one valid chart request from each excluded
    // browser context, even though the shipped loader never exposes a bridge
    // there. This separately proves the production IPC guard.
    const probePreload = path.join(dir, "boundary-preload.js");
    const request = JSON.stringify([settings.layoutChannel, fixtures[0].text, gate.modes[0]]);
    fs.writeFileSync(probePreload, read(preload) + `
      ;(() => {
        const { contextBridge, ipcRenderer } = require("electron");
        contextBridge.exposeInMainWorld(${JSON.stringify(config.probe)},
          () => ipcRenderer.invoke(...${request}));
      })();
    `);
    const bridges = JSON.stringify([settings.bridge, settings.layoutBridge]);
    for (const [kind, destination] of Object.entries({
      opaque: blank, foreign: gate.otherOrigin + gate.pagePath,
    })) {
      const w = win({ preload: probePreload });
      await w.loadURL(destination);
      const types = bridges + ".map((key) => typeof globalThis[key])";
      assert.deepEqual(await w.webContents.executeJavaScriptInIsolatedWorld(settings.world,
        [{ code: types }]), ["undefined", "undefined"]);
      const reply = await w.webContents.executeJavaScript("window[" + JSON.stringify(config.probe) + "]()");
      assert.equal(reply.kind, "ineligible");
      boundary[kind] = calls.at(-1);
      w.destroy();
    }
    const subframes = win({ preload: probePreload, nodeIntegrationInSubFrames: true });
    await subframes.loadURL(url);
    const rejected = await subframes.webContents.executeJavaScript(`(async () => {
      const frame = document.createElement("iframe");
      const loaded = new Promise((done) => { frame.onload = done; });
      frame.src = ${JSON.stringify(gate.origin + config.directPath)};
      document.body.append(frame);
      await loaded;
      return frame.contentWindow[${JSON.stringify(config.probe)}]();
    })()`);
    assert.equal(rejected.kind, "ineligible");
    boundary.subframe = calls.at(-1);
    assert.equal(boundary.subframe.isMain, false);
    assert.equal(boundary.subframe.origin, gate.origin);
    subframes.destroy();
  }
  const summary = { passed: true, phase, mainPid: process.pid, thread, rendererPid,
    identity, vendorPreload, direct, detached, later, boundary, calls };
  console.log("Detached thread", JSON.stringify(summary));
  fs.writeFileSync(process.env.ELK_POPOUT_RESULT, JSON.stringify(summary, null, 2) + "\n");
  app.exit(0);
}).catch((error) => {
  console.error(error);
  app.exit(2);
});
