// Appended to Anthropic's existing sandboxed preload. The layout code and its
// engine run in neither this privileged preload nor the page's JS world.
(settings, isolatedScript, keepWords, fileLinks) => {
  if (!process.isMainFrame || !settings.origins.includes(window.origin)) return;
  const { contextBridge, ipcRenderer, webFrame } = require("electron");
  const direct = location.origin === window.origin && location.href.startsWith(window.origin + "/");
  // The vendor preserves its opener in the page world only. This is a local
  // scope check, not authorization; the broker uses Chromium's opener.
  if (!direct && !(location.href === settings.detachedUrl &&
      contextBridge.executeInMainWorld({ func: () => Boolean(window.opener) }))) return;

  // Claude's own Mermaid draws in the page world, every kind of diagram, and
  // before we do. This is the one thing changed there; it gives the page nothing.
  try { contextBridge.executeInMainWorld({ func: keepWords, args: [settings.words] }); } catch {
    console.debug(settings.worldName + ": words may be cut or lost");
  }

  // One stylesheet gives every class its look, in Claude's drawings and in ours.
  // It is the reader's own, so it also stands above what a chart says of itself.
  let sheet, edition = -1;
  const show = (looks) => {
    if (typeof looks?.css !== "string" || looks.edition <= edition) return;
    const next = webFrame.insertCSS(looks.css, { cssOrigin: "user" });
    if (sheet !== undefined) webFrame.removeInsertedCSS(sheet);
    sheet = next;
    edition = looks.edition;
  };
  ipcRenderer.on(settings.looks.channel, (_event, looks) => show(looks));
  ipcRenderer.invoke(settings.looks.channel).then(show).catch(() => {
    console.debug(settings.worldName + ": looks unavailable");
  });

  // A press of a link to a file, in a page shown in the preview.
  // What became of a link is written beside the looks.
  const tell = (said) => {
    if (typeof said === "string") ipcRenderer.send(settings.links.channel, said.slice(0, settings.links.saidLength));
  };
  try { contextBridge.executeInMainWorld({ func: fileLinks, args: [settings, null, tell] }); } catch (error) {
    tell("preview: does not listen: " + String(error?.message ?? error));
  }

  // React puts its properties on the page world's DOM wrapper. This single
  // reader returns chart source only; there is no arbitrary code or IPC API
  // exposed to the page. The chart source is data, not executable script.
  function readChart(ticket, attribute, selector, prefix, depth, maxTextSize) {
    const host = document.querySelector(selector + "[" + attribute + '="' + ticket + '"]');
    if (!host) return null;
    const key = Object.keys(host).find((key) => key.startsWith(prefix));
    let fiber = key && host[key];
    for (let i = 0; fiber && i < depth; i++, fiber = fiber.return) {
      const code = fiber.memoizedProps?.code;
      if (typeof code === "string") return code.length <= maxTextSize ? code : null;
    }
    return null;
  }

  try {
    webFrame.setIsolatedWorldInfo(settings.world, { name: settings.worldName });
    contextBridge.exposeInIsolatedWorld(settings.world, settings.bridge, (ticket) => {
      if (typeof ticket !== "string" || !/^[0-9]+$/.test(ticket)) return null;
      const args = [ticket, settings.sourceTicket, settings.hostSelector,
        settings.fiberPrefix, settings.fiberDepth, settings.config.maxTextSize];
      return webFrame.executeJavaScript("(" + readChart.toString() + ")(" +
        args.map((arg) => JSON.stringify(arg)).join(",") + ")");
    });
    const path = new RegExp(settings.links.path), drawingName = new RegExp(settings.links.drawingName);
    contextBridge.exposeInIsolatedWorld(settings.world, settings.links.bridge, (ticket, drawing, file, open) => {
      if (typeof ticket !== "string" || !/^[0-9]+$/.test(ticket) || typeof file !== "string" || !path.test(file) ||
          typeof drawing !== "string" || !drawingName.test(drawing)) return false;
      return webFrame.executeJavaScript("(" + fileLinks.toString() + ")(" + JSON.stringify(settings) + "," +
        JSON.stringify({ ticket, drawing, file, open: open === true }) + ")").then((answer) => {
        tell("chart: " + file + " " + answer.said);
        return answer.opens;
      }, (error) => {
        tell("chart: " + file + " failed: " + String(error?.message ?? error));
        return false;
      });
    });
    contextBridge.exposeInIsolatedWorld(settings.world, settings.layoutBridge, (source, mode) => {
      if (typeof source !== "string" || source.length > settings.config.maxTextSize ||
          typeof mode !== "string" || !Object.hasOwn(settings.modes, mode)) return { kind: "ineligible" };
      return ipcRenderer.invoke(settings.layoutChannel, source, mode);
    });
    webFrame.executeJavaScriptInIsolatedWorld(settings.world, [{ code: isolatedScript }]).then(
      (started) => { if (started !== true) console.debug(settings.worldName + ": unavailable"); },
      () => console.debug(settings.worldName + ": unavailable"),
    );
  } catch {
    console.debug(settings.worldName + ": unavailable");
  }
}
