const fs = require("node:fs");
const [main, settings, worker, drawing, words, engine, looks, firstLooks] = process.argv.slice(2);
process.stdout.write("\n;try { require(" + JSON.stringify(main) + ")(" +
  [JSON.parse(fs.readFileSync(settings, "utf8")), worker, drawing, words, engine, looks, firstLooks]
    .map((item) => JSON.stringify(item)).join(",") + "); } catch { /* keep native diagrams */ }\n");
