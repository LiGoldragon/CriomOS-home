// Appended to Anthropic's existing sandboxed preload. The layout code and its
// engine run in neither this privileged preload nor the page's JS world.
(settings, isolatedScript, keepWords) => {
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
