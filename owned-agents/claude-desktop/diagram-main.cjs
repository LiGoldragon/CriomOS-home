const { app, ipcMain, session, WebContentsView, webContents } = require("electron");
const { readFileSync, writeFileSync } = require("node:fs");
const path = require("node:path");

const opened = new WeakMap();
let tracking = false;

function watchOpeners(contents) {
  contents.prependListener("did-create-window", (window, { url }) => {
    if (window.isDestroyed()) return;
    const child = window.webContents;
    const frame = child.mainFrame, opener = child.opener;
    if (!opener || opener !== contents.mainFrame || !frame || frame.origin !== opener.origin) return;
    // The vendor preload severs the native opener after this event. Keep the
    // browser-verified pair and recheck the current frames and origin at use.
    opened.set(child, { frame, opener, parent: contents, url, origin: opener.origin });
    child.on("did-navigate", (_event, destination) => {
      if (destination !== url) opened.delete(child);
    });
  });
}

module.exports = (settings, workerFile, drawingFile, wordsFile, engineFile, looksReader, firstLooks) => {
  if (!tracking) {
    tracking = true;
    webContents.getAllWebContents().forEach(watchOpeners);
    app.on("web-contents-created", (_event, contents) => watchOpeners(contents));
  }
  let offline, initScript, worker, serial = 0, requests = 0, idle;
  let turn = Promise.resolve(), closing = false;
  const pending = new Set();
  const starts = new RegExp(settings.sourceStart);
  const excluded = settings.leaveSource.map((pattern) => new RegExp(pattern, "im"));
  const eligible = (source) => typeof source === "string" && source.length <= settings.config.maxTextSize &&
    starts.test(source) && !excluded.some((pattern) => pattern.test(source));

  function distinct(contents, pid) {
    return pid > 0 && !webContents.getAllWebContents().some(
      (other) => other !== contents && !other.isDestroyed() && other.getOSProcessId() === pid);
  }

  async function stop(entry) {
    if (worker === entry) worker = undefined;
    if (!entry || entry.contents.isDestroyed()) return;
    const contents = entry.contents;
    await new Promise((resolve) => {
      const ended = () => {
        clearTimeout(grace);
        contents.removeListener("destroyed", ended);
        resolve();
      };
      const grace = setTimeout(ended, settings.stopGraceMs);
      contents.once("destroyed", ended);
      // Do not ask the renderer to unload or deliberately crash it. The
      // dedicated view is the only user of its process, independently of chat.
      try { contents.close({ waitForBeforeUnload: false }); } catch { ended(); }
    });
  }

  function makeWorker() {
    if (!offline) {
      offline = session.fromPartition(settings.partition, { cache: false });
      offline.setPermissionCheckHandler(() => false);
      offline.setPermissionRequestHandler((_w, _p, answer) => answer(false));
      offline.webRequest.onBeforeRequest((_request, answer) => {
        requests++;
        answer({ cancel: true });
      });
      offline.on("will-download", (event) => event.preventDefault());
    }
    // It is not attached to a window. Its private session keeps it out of the
    // chat renderer's process, and neither cookies nor network are shared.
    const view = new WebContentsView({ webPreferences: {
      session: offline, sandbox: true, contextIsolation: true, nodeIntegration: false,
      backgroundThrottling: false, devTools: false,
    } });
    const contents = view.webContents;
    const entry = { view, contents, pid: 0 };
    contents.setWindowOpenHandler(() => ({ action: "deny" }));
    contents.on("will-frame-navigate", (event) => event.preventDefault());
    contents.on("render-process-gone", () => {
      if (worker === entry) {
        worker = undefined;
        if (!contents.isDestroyed()) contents.close({ waitForBeforeUnload: false });
      }
    });
    contents.on("destroyed", () => { if (worker === entry) worker = undefined; });
    return entry;
  }

  async function ready(entry) {
    const { contents } = entry;
    if (entry.pid) return distinct(contents, entry.pid) && contents.getOSProcessId() === entry.pid;
    await contents.loadURL("about:blank");
    const pid = contents.getOSProcessId();
    if (worker !== entry || !distinct(contents, pid)) return false;
    entry.pid = pid;
    initScript ??= [
      "(" + readFileSync(workerFile, "utf8") + ")(" + JSON.stringify(settings) +
      ",(" + readFileSync(drawingFile, "utf8") + ")(" + JSON.stringify(settings) + "), () => {",
      "(" + readFileSync(wordsFile, "utf8") + ")(" + JSON.stringify(settings.words) + ");",
      readFileSync(engineFile, "utf8"),
      ";const engine = globalThis.criomosFlowchartEngine; delete globalThis.criomosFlowchartEngine; return engine; })",
    ].join("\n");
    return await contents.executeJavaScript(initScript) === true;
  }

  function isChatFrame(event) {
    if (event.sender.isDestroyed()) return false;
    const frame = event.senderFrame;
    if (!frame || frame !== event.sender.mainFrame || !settings.origins.includes(frame.origin)) return false;
    const origin = frame.origin;
    const firstParty = (candidate) => candidate.origin === origin && candidate.url.startsWith(origin + "/");
    if (firstParty(frame)) return true;
    // A newly opened blank document may not yet have a committed URL.
    if (frame.url !== "" && frame.url !== settings.detachedUrl) return false;
    const birth = opened.get(event.sender);
    return Boolean(birth && birth.url === settings.detachedUrl && birth.frame === frame &&
      birth.origin === origin && !birth.parent.isDestroyed() &&
      birth.opener === birth.parent.mainFrame && firstParty(birth.opener));
  }

  async function draw(source, mode) {
    clearTimeout(idle);
    const id = ++serial;
    let timer, entry;
    let expired = false;
    try {
      entry = worker ??= makeWorker();
      const since = requests;
      const work = (async () => {
        if (!await ready(entry)) return { kind: "unavailable" };
        if (expired) return { kind: "deadline" };
        const result = await entry.contents.executeJavaScript(
          "globalThis.criomosLayout(" + JSON.stringify({ source, mode, id }) + ")");
        if (since !== requests) return { kind: "resource" };
        if (!result || Buffer.byteLength(JSON.stringify(result)) > settings.maxOutputBytes) return { kind: "size" };
        return result;
      })().catch(() => ({ kind: "unavailable" }));
      const result = await Promise.race([work, new Promise((resolve) => {
        timer = setTimeout(() => {
          expired = true;
          resolve({ kind: "deadline" });
        }, settings.limitMs);
      })]);
      if (expired || result.kind === "unavailable") await stop(entry);
      return result;
    } catch {
      await stop(entry);
      return { kind: "unavailable" };
    } finally {
      clearTimeout(timer);
      if (!closing) idle = setTimeout(() => { void stop(worker); }, settings.workerIdleMs);
    }
  }

  ipcMain.handle(settings.layoutChannel, async (event, source, mode) => {
    if (closing || !isChatFrame(event) || !eligible(source) ||
        typeof mode !== "string" || !Object.hasOwn(settings.modes, mode)) return { kind: "ineligible" };
    const sender = event.sender.id;
    // One outstanding request per window. Completion grants the next turn;
    // the window never asks again on a clock.
    if (pending.has(sender)) return { kind: "busy" };
    pending.add(sender);
    const drawing = turn.then(() =>
      !closing && isChatFrame(event) ? draw(source, mode) : { kind: "ineligible" });
    turn = drawing.catch(() => {});
    try { return await drawing; }
    catch { return { kind: "unavailable" }; }
    finally { pending.delete(sender); }
  });

  // The looks go to each chat window as one stylesheet, and again when the
  // user's file has changed. A window asks once, when it opens.
  const shown = new Set();
  let edition = 0;
  const looks = require(looksReader)(settings, app.getPath("appData"), firstLooks, (css) => {
    edition++;
    for (const contents of shown) if (!contents.isDestroyed()) contents.send(settings.looks.channel, { css, edition });
  });
  ipcMain.handle(settings.looks.channel, (event) => {
    if (!isChatFrame(event)) return null;
    const contents = event.sender;
    if (!shown.has(contents)) {
      shown.add(contents);
      contents.once("destroyed", () => shown.delete(contents));
    }
    return { css: looks.css, edition };
  });

  // What became of each link, the last lines of it: why a press did nothing is
  // told by the file alone. The same words stand once, at their last time.
  const trace = path.join(app.getPath("appData"), settings.links.trace);
  let said = [];
  try { said = readFileSync(trace, "utf8").split("\n").filter(Boolean); } catch { /* the first */ }
  ipcMain.on(settings.links.channel, (event, words) => {
    if (!isChatFrame(event) || typeof words !== "string" || words.length > settings.links.saidLength) return;
    const line = settings.version + " " + words.replace(/\s+/g, " ");
    said = said.filter((old) => old.slice(old.indexOf(" ") + 1) !== line);
    said.push(new Date().toISOString() + " " + line);
    said = said.slice(-settings.links.saidLines);
    try { writeFileSync(trace, said.join("\n") + "\n"); } catch { /* the links stand */ }
  });

  app.once("will-quit", () => {
    closing = true;
    clearTimeout(idle);
    void stop(worker);
  });
};
