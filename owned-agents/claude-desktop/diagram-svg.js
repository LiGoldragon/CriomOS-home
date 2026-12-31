// The wire value is a tree of SVG elements, attributes and plain text, not
// markup or CSS. The chat renderer checks the whole value before making nodes.
(settings) => {
  const spec = settings.drawing;
  const ns = "http://www.w3.org/2000/svg";
  const tags = new Set(spec.tags);
  const geom = new Set(spec.geometry);
  const lengths = new Set(spec.lengths);
  const keys = new Set(spec.words);
  const classes = new Set([...spec.classes,
    ...Object.values(settings.modes).flatMap((mode) => Object.keys(mode.classes))]);
  const numbers = /^[0-9eE.,%+\-\s]+$/;
  const color = /^(?:none|transparent|rgba?\([0-9.,% /]+\))$/;
  const id = new RegExp("^" + spec.idPrefix + "[0-9]+-[0-9]+$");
  const local = /^url\(#([\w-]+)\)$/;
  const styles = spec.styles;
  const validStyle = (name, value) => {
    if (styles.colors.includes(name)) return color.test(value);
    if (styles.numbers.includes(name)) return /^(?:none|normal|[+\-0-9.,%\spx]+)$/.test(value);
    return Object.hasOwn(styles.words, name) && styles.words[name].includes(value);
  };
  const valid = (name, value) => {
    if (typeof value !== "string" || value.length > spec.maxAttributeChars) return false;
    if (lengths.has(name)) return /^[+\-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+\-]?\d+)?(?:em|rem|ex|ch|px|pt|pc|cm|mm|in|%)?$/.test(value);
    if (geom.has(name)) return numbers.test(value);
    if (keys.has(name)) return true;
    if (name === "d") return /^[0-9eE.,+\-\sMmLlHhVvCcSsQqTtAaZz]+$/.test(value);
    if (name === "transform") return /^(?:(?:matrix|translate|scale|rotate|skewX|skewY)\([0-9eE.,+\-\s]+\)\s*)+$/.test(value);
    if (name === "id") return id.test(value);
    if (name === "class") return value.split(" ").every((part) => classes.has(part));
    if (spec.references.includes(name)) return id.test(local.exec(value)?.[1] ?? "");
    return validStyle(name, value);
  };
  const styled = [...styles.colors, ...styles.numbers, ...Object.keys(styles.words)];
  const styleTags = new Set(spec.styleTags);
  const textTags = new Set(spec.textTags);
  const textOnly = new Set(spec.textStyles);

  function encode(svg, job) {
    let count = 0;
    const ids = new Map();
    for (const node of svg.querySelectorAll("[id]")) {
      ids.set(node.id, spec.idPrefix + job + "-" + (ids.size + 1));
    }
    function tree(node, depth) {
      if (++count > spec.maxItems || depth > spec.maxDepth) throw Error("drawing size");
      if (node.nodeType === 3) return node.data;
      if (node.namespaceURI !== ns || !tags.has(node.localName)) throw Error("drawing element");
      const attrs = new Map();
      const put = (name, value) => { if (valid(name, value)) attrs.set(name, value); };
      for (const {name, value} of node.attributes) {
        if (name === "id") { if (ids.has(value)) put(name, ids.get(value)); }
        else if (name === "class") {
          const kept = value.split(/\s+/).filter((part) => classes.has(part));
          if (kept.length) put(name, kept.join(" "));
        } else if (spec.references.includes(name)) {
          const target = ids.get(/^url\(["']?#([^"')]+)["']?\)$/.exec(value)?.[1]);
          if (!target) throw Error("drawing reference");
          put(name, "url(#" + target + ")");
        } else put(name, value);
      }
      if (styleTags.has(node.localName)) {
        const css = getComputedStyle(node);
        for (const name of styled) {
          if (textOnly.has(name) && !textTags.has(node.localName)) continue;
          const value = css.getPropertyValue(name).trim();
          if (spec.styleDefaults[name] !== value) put(name, value);
        }
      }
      // The source stylesheet is used only in the offline renderer.
      const children = [...node.childNodes].filter((n) => n.nodeType === 3 ||
        (n.nodeType === 1 && !spec.omit.includes(n.localName))).map((n) => tree(n, depth + 1));
      return [node.localName, [...attrs], children];
    }
    return tree(svg, 0);
  }

  function decode(value) {
    let count = 0;
    const ids = new Set();
    const refs = [];
    function checked(node, depth = 0) {
      if (++count > spec.maxItems || depth > spec.maxDepth) return false;
      const top = depth === 0;
      if (typeof node === "string") return !top && node.length <= spec.maxAttributeChars;
      if (!Array.isArray(node) || node.length !== 3) return false;
      const [tag, attrs, children] = node;
      if (top ? tag !== "svg" : tag === "svg" || !tags.has(tag)) return false;
      if (!Array.isArray(attrs) || attrs.length > spec.maxAttributes || !Array.isArray(children)) return false;
      const seen = new Set();
      for (const pair of attrs) {
        if (!Array.isArray(pair) || pair.length !== 2) return false;
        const [key, val] = pair;
        if (seen.has(key) || !valid(key, val)) return false;
        seen.add(key);
        if (key === "id") {
          if (ids.has(val)) return false;
          ids.add(val);
        }
        if (spec.references.includes(key)) refs.push(local.exec(val)[1]);
      }
      return children.every((child) => checked(child, depth + 1));
    }
    if (!checked(value) || !refs.every((ref) => ids.has(ref))) return null;
    const [, attrs] = value;
    const box = attrs.find(([name]) => name === "viewBox")?.[1].trim().split(/[\s,]+/).map(Number);
    if (box?.length !== 4 || !box.every(Number.isFinite) || box[2] <= 0 || box[3] <= 0) return null;
    function make(node) {
      if (typeof node === "string") return document.createTextNode(node);
      const [tag, attributes, children] = node;
      const element = document.createElementNS(ns, tag);
      for (const [key, val] of attributes) element.setAttribute(key, val);
      for (const child of children) element.appendChild(make(child));
      return element;
    }
    const svg = make(value);
    svg.setAttribute("xmlns", ns);
    // Known font, not one named by the chart; no chart CSS enters the page.
    svg.style.fontFamily = settings.config.fontFamily;
    svg.style.maxWidth = box[2] + "px";
    return svg;
  }
  return { encode, decode };
}
