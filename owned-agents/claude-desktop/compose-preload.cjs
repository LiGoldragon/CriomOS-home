// Build-time composition of the byte-exact main-view suffix. It holds no engine.
const fs = require("node:fs");
const [loaderFile, routineFile, settingsFile, drawingFile, wordsFile, linksFile, marksFile] = process.argv.slice(2);
const read = (file) => fs.readFileSync(file, "utf8").trim();
const settings = JSON.stringify(JSON.parse(read(settingsFile)));
const isolated = "(" + read(routineFile) + ")(" + settings +
  ",(" + read(drawingFile) + ")(" + settings + "),(" + read(marksFile) + ")(" + settings + "))";
process.stdout.write("\n;(" + read(loaderFile) + "\n)(" + settings + "," + JSON.stringify(isolated) +
  ",(" + read(wordsFile) + "\n),(" + read(linksFile) + "\n));\n");
