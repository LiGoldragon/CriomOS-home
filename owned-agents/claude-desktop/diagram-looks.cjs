// The looks of the classes stand in a file of the user's own, read while the app
// runs. The file system tells of a change; nothing asks it again. A file that
// cannot be read, or says what a look may not say, leaves the last good looks.
const fs = require("node:fs");
const path = require("node:path");

// From the looks to the one stylesheet. It sets paint alone, so no text is
// measured anew and nothing in a drawing can move.
function stylesheet(settings, source) {
  const { looks: spec, marks, modes } = settings;
  const looks = JSON.parse(source);
  const plain = (value) => value !== null && typeof value === "object" && !Array.isArray(value);
  if (!plain(looks)) throw Error("the file is not an object of classes");
  const className = new RegExp(spec.className), names = Object.keys(modes);
  const variables = Object.fromEntries(names.map((mode) => [mode, []]));
  // What is not the same in each mode is set by a variable of the mode.
  const byMode = (variable, values) => {
    for (const mode of names) variables[mode].push(variable + ":" + values[mode]);
    return "var(" + variable + ")";
  };
  let fixed = 0;
  const given = (value) => plain(value) ? byMode("--criomos-fixed-" + ++fixed, value) : value;
  // The browser sets a rule aside for every element whose own name it does not
  // bear, but tries one that ends in a choice of names on each element of the page.
  const spread = (selector) => {
    const [, before, choice] = /^(.*):is\(([^()]*)\)$/.exec(selector) ?? [];
    return choice ? choice.split(",").map((one) => before + one.trim()) : [selector];
  };
  // A part without a name is that part in any look.
  const place = (selector, name) => selector.replace(/\{(\w+)\}/g, (_all, part) => part === "class" ? "g." + name :
    "[" + marks.attribute + part + (name === undefined ? "" : '~="' + name + '"') + "]");
  const rules = spec.always.map(([part, sets, value]) =>
    spec.chart + " " + place(part) + "{" + sets + ":" + given(value) + "!important}");
  for (const [name, look] of Object.entries(looks)) {
    if (!className.test(name)) throw Error(name + ": not a class name");
    if (spec.reserved.includes(name)) throw Error(name + ": Mermaid's own name");
    if (!plain(look)) throw Error(name + ": not an object");
    for (const [property, value] of Object.entries(look)) {
      const paint = Object.hasOwn(spec.paint, property) && spec.paint[property];
      if (!paint) throw Error(name + ": " + property + " is not one of " + Object.keys(spec.paint).join(", "));
      const values = Object.fromEntries(names.map((mode) => [mode, plain(value) ? value[mode] : value]));
      for (const mode of names) if (typeof values[mode] !== "string" || !new RegExp(paint.value).test(values[mode])) {
        throw Error(name + ": " + property + ", " + mode + ": " + JSON.stringify(values[mode] ?? null) + " cannot be used");
      }
      const shown = byMode("--criomos-look-" + name + "-" + property, values);
      for (const [part, sets, unless = "", value = shown] of paint.sets) {
        rules.push(spec.parts[part].flatMap(spread).map((one) => spec.chart + " " + place(one, name) + unless).join(",") +
          "{" + sets + ":" + given(value) + "!important}");
      }
    }
  }
  // The nearest mode counts: that of the chart, or, where Claude shows a copy of
  // the drawing, as in its expanded view, that of the part of the page it is in.
  return [...names.map((mode) => spec.modeAttributes.map((name) => "[" + name + '="' + mode + '"]').join(",") +
    "{" + variables[mode].join(";") + "}"),
    ...rules].join("\n");
}

module.exports = (settings, home, firstFile, changed) => {
  const spec = settings.looks;
  const file = path.join(home, spec.file), dir = path.dirname(file);
  const lastGood = path.join(dir, spec.lastGood), refused = path.join(dir, spec.refused);
  const state = { css: "" };
  let good, timer, watched = "", watchers = [];

  function take(source) {
    const css = stylesheet(settings, source);
    good = source;
    if (css === state.css) return;
    state.css = css;
    changed(css);
  }
  function read() {
    let source;
    try {
      source = fs.readFileSync(file, "utf8");
      take(source);
      if (!fs.existsSync(lastGood) || fs.readFileSync(lastGood, "utf8") !== source) fs.writeFileSync(lastGood, source);
      fs.rmSync(refused, { force: true });
    } catch (error) {
      // Said beside the file, where whoever changed it looks.
      try { fs.writeFileSync(refused, String(error?.message ?? error) + "\n"); } catch { /* the looks stand */ }
    }
  }
  function watch() {
    // The directory is watched, not the file: an editor may put a new file in
    // its place. A link is followed to where its file stands.
    const places = new Set([dir]);
    try { places.add(path.dirname(fs.realpathSync(file))); } catch { /* no file now */ }
    const key = [...places].join("\n");
    if (key === watched) return;
    watchers.forEach((watcher) => watcher.close());
    watched = key;
    watchers = [...places].map((place) => {
      const watcher = fs.watch(place, { persistent: false }, (_event, name) => {
        if ([spec.lastGood, spec.refused, path.basename(settings.links.trace)].includes(name)) return;
        clearTimeout(timer);
        timer = setTimeout(settle, spec.settleMs);
      });
      watcher.on("error", () => { watched = ""; });
      return watcher;
    });
  }
  function begin() {
    fs.mkdirSync(dir, { recursive: true });
    if (!fs.existsSync(file)) fs.writeFileSync(file, good ?? fs.readFileSync(firstFile, "utf8"), { flag: "wx" });
    watched = "";
    watch();
  }
  function settle() {
    try { if (fs.existsSync(dir)) watch(); else begin(); } catch { /* the looks stand */ }
    read();
  }

  try { begin(); } catch { /* read what can be read */ }
  read();
  for (const other of [lastGood, firstFile]) {
    if (good !== undefined) break;
    try { take(fs.readFileSync(other, "utf8")); } catch { /* the next */ }
  }
  return state;
};
