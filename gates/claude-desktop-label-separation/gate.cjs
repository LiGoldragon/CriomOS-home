// Electron entry for the label-separation gate. It runs the package's own
// Electron with the package's own main-view preload, serves the gate page at
// the first-party origin the preload is scoped to, and writes the result.
const { app, BrowserWindow, protocol } = require("electron");
const fs = require("node:fs");
const path = require("node:path");

const read = (file) => fs.readFileSync(file, "utf8");
const gate = JSON.parse(read(process.env.CRIOMOS_LABEL_GATE));
const separation = JSON.parse(read(process.env.CRIOMOS_LABEL_SEPARATION));
const fixtureDirectory = process.env.CRIOMOS_LABEL_FIXTURES;
const fixtures = fs.readdirSync(fixtureDirectory).sort().map((name) => ({
  name,
  text: read(path.join(fixtureDirectory, name)),
}));
const page = `<!doctype html><html><head><meta charset="utf-8">` +
  `<script src="${gate.mermaidPath}"></script><script src="${gate.scriptPath}"></script>` +
  `</head><body style="margin:0"></body></html>`;
const served = {
  [gate.pagePath]: { body: page, type: "text/html" },
  [gate.mermaidPath]: { body: read(process.env.CRIOMOS_LABEL_MERMAID), type: "text/javascript" },
  [gate.scriptPath]: { body: read(process.env.CRIOMOS_LABEL_PAGE), type: "text/javascript" },
};

app.whenReady().then(async () => {
  protocol.handle("https", (request) => {
    const url = new URL(request.url);
    const file = url.origin === gate.origin ? served[url.pathname] : undefined;
    return file
      ? new Response(file.body, { headers: { "content-type": file.type } })
      : new Response("", { status: 404 });
  });
  const window = new BrowserWindow({
    width: gate.window.width,
    height: gate.window.height,
    webPreferences: {
      preload: process.env.CRIOMOS_LABEL_PRELOAD,
      sandbox: true,
      contextIsolation: true,
    },
  });
  await window.loadURL(gate.origin + gate.pagePath);
  const result = await window.webContents.executeJavaScript(
    `runGate(${JSON.stringify({ gate, separation, fixtures })})`,
  );
  fs.writeFileSync(process.env.CRIOMOS_LABEL_RESULT, JSON.stringify(result, null, 2) + "\n");
  app.exit(result.passed ? 0 : 1);
}).catch((error) => {
  console.error(error);
  app.exit(2);
});
