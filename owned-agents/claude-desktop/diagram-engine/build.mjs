import { build } from "esbuild";
import { readFileSync, writeFileSync } from "node:fs";
import { basename } from "node:path";

// Exact lazy entries of the locked Mermaid release. Shared rendering,
// parsing and typography support stay; no other diagram or layout is bundled.
const wanted = new Set(["flowDiagram-JAYNFW54.mjs", "elk-O5DQBFGD.mjs"]);
// A line without words is laid with no length of its own, and a dotted one is then
// too short to be seen as dotted. The layout is told of the least it must have.
const elk = "elk-O5DQBFGD.mjs";
const measure = ["width: edge.width ?? 0,", "height: edge.height ?? 0,", 'text: edge.label ?? "",'];
const least = '(edge.thickness === "invisible" ? 0 : globalThis.criomosLeastLine ?? 0)';
const included = new Set();
const omitted = new Set();
let measuresTransitions = false;
const slice = {
  name: "flowchart-elk",
  setup(bundle) {
    bundle.onResolve({ filter: /.*/ }, ({ kind, importer, path }) => {
      if (kind !== "dynamic-import" || !importer.includes("/node_modules/mermaid/dist/")) return;
      const name = basename(path);
      if (/^stateDiagram-v2-[A-Z0-9]+\.mjs$/.test(name)) wanted.add(name);
      if (wanted.has(name)) {
        included.add(name);
        return;
      }
      omitted.add(name);
      return { path: name, namespace: "not-in-flowchart-elk" };
    });
    // A state transition can carry a sentence. Measure it at the state's
    // wrap width before ELK decides how much room the sentence will need.
    bundle.onLoad({ filter: /mermaid\/dist\/chunks\/mermaid\.core\/chunk-[A-Z0-9]+\.mjs$/ }, ({ path }) => {
      const source = readFileSync(path, "utf8");
      const where = "const markdownWidth = void 0;";
      if (!source.includes(where)) return;
      if (source.split(where).length !== 2 || !source.includes("insertEdgeLabel")) throw Error("edge typography changed");
      measuresTransitions = true;
      return { loader: "js", contents: source.replace(where, "const markdownWidth = globalThis.criomosStateGraph?.width;") };
    });
    bundle.onLoad({ filter: new RegExp(elk.replace(".", "\\.") + "$") }, ({ path }) => {
      let source = readFileSync(path, "utf8");
      for (const given of measure) {
        if (source.split(" " + given).length !== 2) throw Error("the Mermaid release measures its lines elsewhere");
        const [name, value] = given.slice(0, -1).split(": ");
        // The layout passes over words that are none.
        source = source.replace(" " + given, () => " " + name + ": " + (name === "text"
          ? "edge.label || (" + least + ' ? " " : "")' : "Math.max(" + value + ", " + least + ")") + ",");
      }
      // The flowchart renderer trims a frame to the bends of its lines,
      // disregarding their words. Keep ELK's own frame for a state.
      for (const [call, before] of [
        ["const graph = await runElkLayout(elk, layoutState.elkGraph, elkContext.log);",
          "globalThis.criomosStateGraph?.arrange(layoutState.elkGraph); "],
        ["evenGroupFrames(graph.children ?? [], layoutState, nodeById, graph);",
          "if (!globalThis.criomosStateGraph) "],
      ]) {
        if (source.split(call).length !== 2) throw Error("Mermaid's ELK layout changed");
        source = source.replace(call, before + call);
      }
      return { loader: "js", contents: source };
    });
    bundle.onLoad({ filter: /.*/, namespace: "not-in-flowchart-elk" }, () => ({
      contents: 'throw Error("this engine holds only flowcharts, state diagrams and ELK");',
    }));
  },
};
const { metafile } = await build({
  stdin: {
    contents: 'import engine from "mermaid"; globalThis.criomosFlowchartEngine = engine;',
    resolveDir: process.cwd(),
  },
  bundle: true,
  format: "iife",
  minify: true,
  outfile: "flowchart-elk.js",
  metafile: true,
  legalComments: "eof",
  plugins: [slice],
});
const output = metafile.outputs["flowchart-elk.js"];
const inputs = Object.keys(output.inputs).map((name) => basename(name));
if (!measuresTransitions || output.imports.length || [...wanted].some((name) => !included.has(name) || !inputs.includes(name))) {
  throw Error("the Mermaid release no longer has the expected flowchart/ELK boundaries");
}
for (const name of Object.keys(output.inputs)) {
  if (name.includes("/node_modules/mermaid/dist/") || name.startsWith("node_modules/mermaid/dist/")) {
    if (omitted.has(basename(name))) throw Error("an excluded renderer entered the bundle");
  }
}
writeFileSync("bundle.json", JSON.stringify({
  bytes: output.bytes,
  lazyEntries: [...included].sort(),
  omittedLazyEntries: [...omitted].sort(),
}, null, 2) + "\n");
