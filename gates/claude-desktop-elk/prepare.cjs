const fs = require("node:fs");
const path = require("node:path");
const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
const [dir, settingsFile, gateFile, preload, main, engine, composePreload, composeMain,
  loader, routine, broker, worker, drawing, words, looks, firstLooks, links, marks] = process.argv.slice(2);
const settings = JSON.parse(fs.readFileSync(settingsFile, "utf8"));
const gate = JSON.parse(fs.readFileSync(gateFile, "utf8"));
const read = (file) => fs.readFileSync(file, "utf8");
const save = (file, data) => {
  const p = path.join(dir, file);
  fs.writeFileSync(p, data);
  return p;
};

function prefix(name, suffix) {
  const whole = fs.readFileSync(path.join(dir, "shipped", name));
  const bytes = fs.readFileSync(suffix);
  assert.ok(whole.length > bytes.length && whole.subarray(-bytes.length).equals(bytes), name);
  return whole.subarray(0, -bytes.length);
}
const native = prefix(settings.preload, preload);
prefix(settings.main, main);
save("native-preload.js", native);
const variants = {};

function make(name, patch, { engineFile = engine, loaderFile = loader } = {}) {
  const config = { ...settings, ...patch, workerIdleMs: gate.fixtureWorkerIdleMs,
    layoutChannel: settings.layoutChannel + ":" + name, partition: settings.partition + "-" + name,
    looks: { ...settings.looks, channel: settings.looks.channel + ":" + name } };
  const configFile = save(name + ".json", JSON.stringify(config));
  const suffix = execFileSync(process.execPath, [composePreload, loaderFile, routine, configFile, drawing, words, links, marks]);
  save(name + "-preload.js", Buffer.concat([native, suffix]));
  save(name + "-main.js", execFileSync(process.execPath,
    [composeMain, broker, configFile, worker, drawing, words, engineFile, looks, firstLooks]));
  variants[name] = { channel: config.layoutChannel, partition: config.partition };
}
function wrap(code) {
  return read(engine) + "\n;{ const mermaid = globalThis.criomosFlowchartEngine; " +
    "const render = mermaid.render; mermaid.render = async (...args) => { " +
    code + "\n return await render(...args); }; }\n";
}
make("contention", {}, { engineFile: save("contention-engine.js", wrap(
  "await new Promise((resolve) => setTimeout(resolve, " + JSON.stringify(gate.popout.contentionMs) + "));")) });
make("immediate", { quietMs: 0 });
make("generous", { maxNodes: gate.gridSide ** 2, maxOutputBytes: gate.gridOutputBytes,
  drawing: { ...settings.drawing, maxItems: gate.gridDrawingItems },
  config: { ...settings.config, maxEdges: 2 * gate.gridSide * (gate.gridSide - 1) } });
make("throws", {}, { engineFile: save("throws-engine.js", wrap('throw Error("fixture");')) });
make("unreadable", {}, { engineFile: save("unreadable-engine.js", "(((") });
make("stuck", { limitMs: gate.stuckLimitMs }, { engineFile: save("stuck-engine.js", wrap(
  'if (args[1].includes("fixtureSpin")) { for (;;) {} }\n' +
  'if (args[1].includes("fixturePending")) return new Promise(() => {});')) });
const guardStart = "  if (!process.isMainFrame";
const guardEnd = "  // React puts";
const loaderSource = read(loader);
const start = loaderSource.indexOf(guardStart), end = loaderSource.indexOf(guardEnd);
assert.ok(start >= 0 && end > start);
make("no-origin-filter", {}, { loaderFile: save("unguarded-loader.js",
  loaderSource.slice(0, start) +
  '  const { contextBridge, ipcRenderer, webFrame } = require("electron");\n' +
  loaderSource.slice(end)) });

const probeEngine = save("probe-engine.js", wrap(
  'console.debug("fixture requests before SVG"); await new Promise((done) => {' +
  'const img = new Image(); img.onload = img.onerror = done; img.src = ' +
  JSON.stringify(gate.probeUrl) + '; });'));
make("probe", {}, { engineFile: probeEngine });
make("probe-network", { workerCsp: settings.workerCsp + "; img-src " + new URL(gate.probeUrl).origin },
  { engineFile: probeEngine });
save("variants.json", JSON.stringify(variants));
