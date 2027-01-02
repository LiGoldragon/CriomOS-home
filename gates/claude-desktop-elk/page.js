window.runGate = async ({ gate, settings, fixtures, action, looks, marks }) => {
  const body = document.body;
  body.style.cssText = "margin:12px;font-family:Arial,sans-serif";
  const waitFrame = () => new Promise(requestAnimationFrame);
  const wait = (ms) => new Promise((done) => setTimeout(done, ms));
  const id = settings.marker;
  let n = body.querySelectorAll(settings.hostSelector).length;

  async function until(test, timeout = gate.settleTimeoutMs) {
    const end = performance.now() + timeout;
    do {
      if (test()) return true;
      await waitFrame();
    } while (performance.now() < end);
    return false;
  }

  function color(mode) {
    const dark = mode === "dark";
    body.style.background = dark ? "#1f1e1d" : "#ffffff";
    body.style.color = dark ? "#E5E5E5" : "#191919";
    mermaid.initialize({
      ...settings.config,
      layout: "dagre",
      maxTextSize: settings.config.maxTextSize * 2,
      maxEdges: settings.config.maxEdges * 2,
      themeVariables: settings.modes[mode].themeVariables,
    });
  }

  async function native(text) {
    // Claude sets this global for as long as it draws a chart.
    globalThis[settings.words.whileDrawing] = {};
    try { return (await mermaid.render("native-" + ++n, text)).svg; }
    finally { globalThis[settings.words.whileDrawing] = undefined; }
  }

  function mount(width, mode, withSource, eligible = true) {
    const host = document.createElement("div");
    if (eligible) host.setAttribute(settings.modeAttribute, mode);
    host.style.cssText = "width:" + width + "px;margin-bottom:14px";
    const shadow = host.attachShadow({ mode: "open" });
    const style = document.createElement("style");
    style.textContent = gate.hostStyle;
    const frame = document.createElement("div");
    shadow.append(style, frame);
    // Stand-in for React's page-world property on the vendor component. The
    // production preload must still fetch it across the actual world boundary.
    const fiber = { memoizedProps: {} };
    if (withSource) host[settings.fiberPrefix + "gate"] = { return: fiber };

    return {
      host,
      get svg() { return frame.querySelector("svg"); },
      get elk() { return this.svg?.getAttribute(id) === settings.version; },
      text() { return this.svg?.textContent.replace(/\s+/g, " "); },
      draw(source, markup) {
        fiber.memoizedProps = { code: source };
        frame.innerHTML = markup;
        return this.svg;
      },
    };
  }

  function measure(svg) {
    const labelNodes = [...svg.querySelectorAll("g.edgeLabel")];
    const box = (element) => element.getBoundingClientRect();
    const labels = labelNodes.map((element) => ({
      id: element.querySelector("[data-id]")?.getAttribute("data-id"),
      box: box(element),
    })).filter(({ box }) => box.width && box.height);
    const intersects = (a, b) => Math.min(a.right, b.right) > Math.max(a.left, b.left) &&
      Math.min(a.bottom, b.bottom) > Math.max(a.top, b.top);
    const lines = [...svg.querySelectorAll("path.flowchart-link")].map((path) => {
      const length = path.getTotalLength(), steps = Math.max(2, Math.ceil(length / gate.lineStepPx));
      const matrix = path.getScreenCTM();
      return { id: path.getAttribute("data-id"), points: Array.from({ length: steps + 1 },
        (_, i) => path.getPointAtLength(length * i / steps).matrixTransform(matrix)) };
    });
    const turn = (a, b, c) => (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
    let crossings = 0, through = 0, overlaps = 0;
    for (let i = 0; i < lines.length; i++) for (let j = i + 1; j < lines.length; j++) {
      const a = lines[i].points, b = lines[j].points;
      const far = (p) => [a[0], a.at(-1), b[0], b.at(-1)].every((end) =>
        Math.hypot(end.x - p.x, end.y - p.y) >= gate.endpointTolerancePx);
      for (let x = 1; x < a.length; x++) for (let y = 1; y < b.length; y++) {
        if (far(a[x]) && turn(a[x - 1], a[x], b[y - 1]) * turn(a[x - 1], a[x], b[y]) < 0 &&
            turn(b[y - 1], b[y], a[x - 1]) * turn(b[y - 1], b[y], a[x]) < 0) crossings++;
      }
    }
    labels.forEach(({ id, box }, i) => {
      overlaps += labels.slice(i + 1).filter((other) => intersects(box, other.box)).length;
      const k = gate.labelInsetPx;
      through += lines.filter((line) => line.id !== id && line.points.some((p) =>
        p.x > box.left + k && p.x < box.right - k && p.y > box.top + k && p.y < box.bottom - k)).length;
    });
    return { crossings, through, overlaps, height: svg.getBoundingClientRect().height };
  }

  // Check the shipped SVG after reconstruction, not the theme's declarations.
  // A group is painted behind its children, not their DOM ancestor.
  function statePaint(svg, mode, name) {
    const all = (selector) => [...svg.querySelectorAll(selector)];
    const box = (e) => e.getBoundingClientRect();
    const inside = (r, p) => r.left <= p.x && p.x <= r.right && r.top <= p.y && p.y <= r.bottom;
    const luminance = (rgb) => {
      const channels = rgb.match(/[\d.]+/g).slice(0, 3).map((c) => c / 255)
        .map((c) => c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4);
      return channels[0] * 0.2126 + channels[1] * 0.7152 + channels[2] * 0.0722;
    };
    const frames = all(settings.states.frame).map(box);
    const grounds = all("rect, .statediagram-note path").filter((shape) => {
      const style = getComputedStyle(shape);
      return !shape.closest("defs, marker") && style.fill !== "none" && !style.fill.endsWith(", 0)") &&
        parseFloat(style.fillOpacity) * parseFloat(style.opacity) > 0;
    }).map((shape) => ({ at: box(shape), fill: getComputedStyle(shape).fill }));
    const failures = [];
    for (const text of all("text > tspan, text:not(:has(tspan))")) {
      if (!text.textContent.trim()) continue;
      const b = box(text), centre = { x: b.left + b.width / 2, y: b.top + b.height / 2 };
      const ground = grounds.findLast(({ at }) => inside(at, centre))?.fill ?? getComputedStyle(body).backgroundColor;
      const ink = luminance(getComputedStyle(text).fill), paper = luminance(ground);
      const ratio = (Math.max(ink, paper) + 0.05) / (Math.min(ink, paper) + 0.05);
      if (!(ratio >= gate.stateContrast)) failures.push(["contrast", text.textContent, ground, ratio]);
    }
    const paths = all("path.transition[data-id]");
    const end = (path, head) => path.getPointAtLength(head ? path.getTotalLength() : 0).matrixTransform(path.getScreenCTM());
    // Measure names and the two arrow landings before the host scales them.
    const scale = svg.getScreenCTM().a;
    for (const text of all(settings.states.label)) {
      const card = box(text.closest("g.node").querySelector(":scope > rect"));
      const rows = [...text.querySelectorAll(settings.states.row)].map(box);
      if (!rows.length || card.width - Math.max(...rows.map((r) => r.width)) > gate.statePaddingPx * scale)
        failures.push(["card width", text.textContent]);
      if (rows.some((r) => Math.abs(r.left + r.width / 2 - card.left - card.width / 2) > gate.stateInsetPx * scale))
        failures.push(["name not centred", text.textContent]);
    }
    if (name.startsWith("state-direction")) {
      const [a, b] = paths;
      const landed = end(a, true), leaves = end(b, false);
      if (Math.hypot(landed.x - leaves.x, landed.y - leaves.y) < gate.endpointTolerancePx * scale)
        failures.push(["return heads meet"]);
    }
    for (const text of all("g.edgeLabel text")) {
      const path = paths.find((p) => p.dataset.id === text.closest("[data-id]").dataset.id);
      if (!text.textContent.trim()) continue;
      if (!path) { failures.push(["missing transition", text.textContent]); continue; }
      const bounds = box(text);
      for (const frame of frames) {
        if (!inside(frame, end(path, false)) || !inside(frame, end(path, true))) continue;
        if (bounds.left < frame.left || bounds.right > frame.right || bounds.top < frame.top || bounds.bottom > frame.bottom)
          failures.push(["outside state", text.textContent]);
      }
    }
    return failures;
  }

  function contents(svg) {
    const labels = (selector) => [...svg.querySelectorAll(selector)].map((element) =>
      element.textContent.replace(/\s/g, "")).filter(Boolean).sort();
    return JSON.stringify([
      labels("g.node"), labels("g.edgeLabel"), labels("g.cluster-label"),
      [...svg.querySelectorAll("path.flowchart-link")].map((edge) => edge.getAttribute("data-id")).sort(),
    ]);
  }

  function frames(card, below) {
    const at = performance.now();
    const result = { nativeFrames: 0, blankFrames: 0, firstNativeMs: null, elkMs: null, shiftPx: null };
    let before, stop = false;
    function view(now) {
      if (stop) return;
      if (card.elk) {
        result.elkMs = Math.round(now - at);
        if (before !== undefined) result.shiftPx = Math.round(below.getBoundingClientRect().top - before);
        return;
      }
      if (card.svg && card.svg.getBoundingClientRect().height > 0) {
        result.nativeFrames++;
        before = below.getBoundingClientRect().top;
        result.firstNativeMs ??= Math.max(0, Math.round(now - at));
      } else result.blankFrames++;
      requestAnimationFrame(view);
    }
    requestAnimationFrame(view);
    return () => { stop = true; return result; };
  }

  function framePaint(svg, mode, name) {
    const frames = [...svg.querySelectorAll("g.cluster > rect")].map((face) => getComputedStyle(face));
    if (frames.length !== 2) return ["missing frames"];
    if (name.startsWith("frame-order")) {
      const probe = new Option().style;
      probe.color = looks.sol.fill[mode];
      return frames.filter((f) => f.fill !== probe.color).map((f) => f.fill);
    }
    const boxes = [...svg.querySelectorAll("g.node > rect")].map((face) => getComputedStyle(face));
    return boxes.length && frames.every((f) => f.strokeWidth === looks.subject["stroke-width"] &&
      boxes.every((b) => b.strokeWidth === f.strokeWidth)) ? [] : ["frame and box borders differ"];
  }

  async function corpus() {
    const cases = [], rounds = [];
    let notice;
    for (const mode of gate.modes) for (const width of gate.widths) {
      body.replaceChildren();
      scrollTo(0, 0);
      color(mode);
      const pairs = [];
      for (const fixture of fixtures.filter(({ name }) => !name.startsWith("sequence-") && !name.startsWith("kanban-") && !name.startsWith("mindmap-"))) {
        const svg = await native(fixture.text);
        const control = mount(width, mode, false, false);
        const newChart = mount(width, mode, true);
        control.draw(fixture.text, svg);
        newChart.draw(fixture.text, svg);
        pairs.push({ name: fixture.name, control, newChart });
      }

      const sentinel = document.createElement("p");
      sentinel.textContent = "Text immediately below the diagram";
      const started = performance.now();
      let settled = true;
      for (const { newChart } of pairs) {
        body.replaceChildren(newChart.host, sentinel);
        scrollTo(0, 0);
        const timing = frames(newChart, sentinel);
        settled = await until(() => newChart.elk, gate.chartObservationMs) && settled;
        await waitFrame();
        notice ??= timing();
        timing();
      }
      const ms = Math.round(performance.now() - started);
      body.replaceChildren(...pairs.map(({ newChart }) => newChart.host));
      const summary = { width, mode, count: pairs.length, ms, settled };
      for (const { name, control, newChart } of pairs) {
        body.append(control.host);
        const a = measure(control.svg), b = measure(newChart.svg);
        const test = { name, width, mode, before: a, after: b,
          same: contents(control.svg) === contents(newChart.svg),
          redrawn: newChart.elk, untouched: !control.elk };
        if (name.startsWith("state-")) test.paint = statePaint(newChart.svg, mode, name);
        if (name.startsWith("frame-")) test.paint = framePaint(newChart.svg, mode, name);
        test.passed = test.same && test.redrawn && test.untouched && !test.paint?.length;
        cases.push(test);
        for (const key of Object.keys(a)) {
          summary[key] ??= { before: 0, after: 0 };
          summary[key].before += a[key];
          summary[key].after += b[key];
        }
      }
      summary.passed = settled && pairs.length === gate.fixtureCount &&
        summary.crossings.after <= summary.crossings.before && summary.through.after <= summary.through.before;
      rounds.push(summary);
    }
    return { cases, rounds, notice, pageHasNoBridge: globalThis[settings.bridge] === undefined,
      passed: rounds.every((round) => round.passed) &&
        rounds.some((round) => round.crossings.after < round.crossings.before ||
          round.through.after < round.through.before) &&
        cases.every((item) => item.passed) && notice.blankFrames === 0 };
  }

  // A word is whole when one drawn row holds it; a text of several still turns.
  async function words() {
    const rows = (svg) => [...svg.querySelectorAll("text > tspan, text:not(:has(tspan))")]
      .map((row) => row.textContent.replace(/\s+/g, " ").trim()).filter(Boolean);
    const read = (svg, names) => ({ rows: rows(svg), cut: names.filter((name) =>
      !rows(svg).some((row) => row.split(" ").some((word) => word.replace(/,$/, "") === name))) });
    const cases = [], ours = ["flowchart", "brackets", "state"];
    for (const [kind, source, names, turned] of [
      ["brackets", fixtures.find(({ name }) => name.startsWith("bracket-names")).text,
        ["Option<DomainBranch>", "Option<Edge>", "Option<Title>", "⟦Option<Code>⟧", "Option<Vec<Node>>",
          "first", "second", "<T>"], "first second"],
      ["bracket mindmap", "mindmap\n  root((Option<DomainBranch>))\n    Option<Title>\n      first<br>second",
        ["Option<DomainBranch>", "Option<Title>", "first", "second"], "first second"],
      ["flowchart", fixtures.find(({ name }) => name.startsWith("long-words")).text,
        ["⟦SendableRequest⟧", "PermaflowConfigurationRequest", "MarkdownFrontMatterDependencies",
          "RefusedUnknownPermaflow", "flow-nexus-messaging-0.2.0.md"], "is refused with RefusedUnknownPermaflow, and its sender is told"],
      ["kept native", 'flowchart LR\n a["⟦SendableRequest⟧"] --> b["a text of several words that turns"]\n' +
        ' %%{init: {}}%%', ["⟦SendableRequest⟧"], "a text of several words that turns"],
      ["state", "stateDiagram-v2\n state \"MarkdownFrontMatterDependenciesOfModule\" as s\n s --> [*]",
        ["MarkdownFrontMatterDependenciesOfModule"]],
    ]) for (const mode of gate.modes) for (const width of gate.widths) {
      body.replaceChildren();
      color(mode);
      const card = mount(width, mode, true);
      card.draw(source, await native(source));
      body.append(card.host);
      const item = { kind, mode, width, native: read(card.svg, names) };
      if (ours.includes(kind) && await until(() => card.elk, gate.chartObservationMs)) item.elk = read(card.svg, names);
      item.passed = [item.native, ...(ours.includes(kind) ? [item.elk] : [])].every((drawn) =>
        drawn && !drawn.cut.length && !drawn.rows.includes(turned));
      cases.push(item);
    }
    // Spring layouts depend on font rounding. Recreate the bad stop
    // at any zoom: put the second branch over the root before observation.
    const maps = fixtures.filter(({ name }) => name.startsWith("mindmap-"));
    const placed = [];
    for (const fixture of maps) for (const mode of gate.modes) {
      body.replaceChildren();
      color(mode);
      const card = mount(gate.widths[0], mode, true);
      const svg = card.draw(fixture.text, await native(fixture.text));
      const spec = settings.nativeLayout.mindmap;
      const nodes = [...svg.querySelectorAll(spec.node)], lines = [...svg.querySelectorAll(spec.edge)];
      const root = nodes[0].getAttribute("transform");
      const leaf = nodes[2], line = lines[1], original = line.getAttribute("d");
      leaf.setAttribute("transform", root);
      body.append(card.host);
      const free = () => {
        const rects = nodes.map((node) => node.getBoundingClientRect());
        const frame = svg.getBoundingClientRect();
        const k = svg.getScreenCTM().a;
        const end = line.getPointAtLength(line.getTotalLength()).matrixTransform(line.getScreenCTM());
        const box = rects[2];
        return card.svg === svg && nodes[0].getAttribute("transform") === root &&
          line.getAttribute("d") !== original && line.hasAttribute(settings.marks.attribute + "line") &&
          end.x >= box.left - 1 && end.x <= box.right + 1 && end.y >= box.top - 1 && end.y <= box.bottom + 1 &&
          rects.every((a, i) => a.left >= frame.left && a.right <= frame.right &&
            a.top >= frame.top && a.bottom <= frame.bottom && rects.slice(0, i).every((b) =>
              Math.max(a.left - b.right, b.left - a.right, a.top - b.bottom, b.top - a.bottom) >=
                k * (spec.gap - spec.epsilon)));
      };
      placed.push({ kind: fixture.name, mode, passed: await until(free, gate.chartObservationMs) });
    }
    for (const fixture of fixtures.filter(({ name }) => /^(sequence-foot|kanban-wide)/.test(name))) {
      body.replaceChildren();
      const card = mount(gate.widths[0], gate.modes[0], true);
      card.draw(fixture.text, await native(fixture.text));
      body.append(card.host);
      const svg = card.svg;
      const tested = () => {
        const frame = svg.getBoundingClientRect();
        if (fixture.name.startsWith("kanban-wide")) {
          const spec = settings.nativeLayout.kanban;
          const widths = [...svg.querySelectorAll(spec.card)].map((card) => card.querySelector(spec.face).width.baseVal.value);
          if (widths.length !== 3 || widths[0] !== widths[1] || widths[1] <= widths[2]) return false;
        }
        return [...svg.querySelectorAll("text")].filter((t) => t.textContent.trim()).every((t) => {
          const r = t.getBoundingClientRect();
          if (r.bottom > frame.bottom + 1) return false;
          const face = t.closest("g.node")?.querySelector(":scope > rect")?.getBoundingClientRect();
          if (face && r.right > face.right + 1) return false;
          return [...svg.querySelectorAll("line.actor-line")].every((line) => {
            const l = line.getBoundingClientRect();
            return l.left <= r.left || l.left >= r.right || l.top >= r.bottom || l.bottom <= r.top;
          });
        });
      };
      placed.push({ kind: fixture.name, passed: await until(tested, gate.chartObservationMs) && card.svg === svg });
    }
    const cut = [...new Intl.Segmenter().segment("漢字")].length;
    const letters = [...new Intl.Segmenter("en", { granularity: "grapheme" }).segment("word")].length;
    // Outside a drawing, and for a whole drawing, the page's own reading stands.
    const plain = (text) => new DOMParser().parseFromString(text, "text/html").body.textContent;
    const reading = plain("Option<Node>") === "Option";
    return { cases, placed, cut, letters, reading, passed: placed.every((item) => item.passed) &&
      cut === 2 && letters === 4 && reading && cases.every((item) => item.passed) };
  }

  // One chart of every kind that bears a class, drawn by Claude or by us, and two
  // that bear none. What they look like is asked for again after each change.
  async function classes() {
    const kinds = {
      flowchart: "flowchart LR\n a([one]):::subject --> b{two}:::added\n b --> c[(three)]\n subgraph s[group]\n c\n end\n class s added\n class c later",
      "flowchart left to Claude": 'flowchart LR\n a[one]:::subject --> b[two]:::added\n %%{init: {}}%%',
      mindmap: "mindmap\n root((one))\n :::subject\n  two\n  :::added",
      state: "stateDiagram-v2\n s1 --> s2\n class s1 subject\n class s2 added",
      class: "classDiagram\n class One:::subject\n class Two:::added\n One --> Two",
      entity: "erDiagram\n CAR:::subject ||--o{ WHEEL : has\n WHEEL {\n string name\n }\n class WHEEL added",
      block: "block-beta\n columns 2\n a[\"one\"] b[\"two\"]\n class a subject\n class b added",
      requirement: "requirementDiagram\n element one {\n type: sim\n }\n element two {\n type: sim\n }\n class one subject\n class two added",
      "own style": "flowchart LR\n a[one]:::subject --> b[two]:::added\n classDef subject fill:#ff0000,stroke:#ff0000\n style b fill:#ff0000",
      "no class": "flowchart LR\n a[one] --> b{two}",
      "no class, mindmap": "mindmap\n root((one))\n  two",
    };
    const cards = [];
    for (const mode of gate.modes) for (const [kind, source] of Object.entries(kinds)) {
      color(mode);
      const card = mount(gate.widths[1], mode, true);
      card.draw(source, await native(source));
      body.append(card.host);
      card.host.scrollIntoView({ block: "center" });
      const ours = (source.startsWith("flowchart") || source.startsWith("stateDiagram")) && !source.includes("%%{");
      const drawn = !ours || await until(() => card.elk, gate.chartObservationMs);
      cards.push({ kind, mode, card, drawn });
    }
    const paint = (svg, name) => {
      const g = svg.querySelector("g.node." + name);
      if (!g) return null;
      // Some kinds paint the ground and the border as two outlines.
      const outlines = [...g.querySelectorAll(":scope > rect, :scope > path, :scope > circle, :scope > polygon, " +
        ":scope > .label-container > path, :scope > .outer-path > path, :scope > g:not([class]) > rect")];
      const ground = outlines.find((e) => e.getAttribute("fill") !== "none");
      const border = outlines.find((e) => e.getAttribute("stroke") !== "none" && getComputedStyle(e).stroke !== "none") ?? ground;
      return [getComputedStyle(ground).fill, getComputedStyle(border).stroke, getComputedStyle(border).strokeWidth,
        getComputedStyle(g.querySelector("text")).fill];
    };
    const everywhere = (svg) => [...svg.querySelectorAll("rect, path, circle, polygon, text, tspan")].map((e) => {
      const css = getComputedStyle(e);
      return [css.fill, css.stroke, css.strokeWidth, css.strokeDasharray].join(" ");
    }).join("\n");
    window.readClasses = () => cards.map(({ kind, mode, card: { svg }, drawn }) => ({ kind, mode, drawn,
      subject: paint(svg, "subject"), added: paint(svg, "added"), all: everywhere(svg), markup: svg.outerHTML,
      boxes: [...svg.querySelectorAll("*")].filter((e) => e.getBBox && !e.closest("defs, marker"))
        .map((e) => { const b = e.getBBox(); return [b.x, b.y, b.width, b.height].join(" "); }).join("\n") }));
    // Claude's expanded view shows a copy, in a host that does not say its mode.
    window.readEnlarged = () => cards.map(({ kind, mode, card: { svg } }) => {
      const dialog = document.createElement("div"), stage = document.createElement("div");
      dialog.dataset.mode = mode;
      dialog.append(stage);
      body.append(dialog);
      const copy = svg.cloneNode(true);
      stage.attachShadow({ mode: "open" }).append(copy);
      const shown = { kind, mode, subject: paint(copy, "subject"), added: paint(copy, "added") };
      dialog.remove();
      return shown;
    });
    return { passed: cards.every(({ drawn }) => drawn), count: cards.length };
  }

  // A class by name in every kind: how many shapes and lines take its look, and
  // the words of the shapes that did.
  async function marked() {
    const shown = {};
    const rgb = (hex) => { const probe = new Option().style; probe.color = hex; return probe.color; };
    for (const mode of gate.modes) for (const [kind, source] of Object.entries(marks)) {
      color(mode);
      const card = mount(gate.widths[1], mode, true);
      card.draw(source, await native(source));
      body.append(card.host);
      card.host.scrollIntoView({ block: "center" });
      const ours = (source.startsWith("flowchart") || source.startsWith("stateDiagram")) && !source.includes("%%{");
      const count = () => {
        const shapes = [...card.svg.querySelectorAll("rect, path, circle, ellipse, polygon, line, stop")]
          .filter((e) => !e.closest("defs, marker, clipPath"));
        const having = (part, value) => shapes.filter((e) => getComputedStyle(e)[part] === rgb(value)).length;
        const ends = [...card.svg.querySelectorAll("marker *")].filter((e) => [getComputedStyle(e).fill, getComputedStyle(e).stroke]
          .includes(rgb(looks.effect.line[mode]))).length;
        return [having("fill", looks.subject.fill[mode]), having("stroke", looks.effect.line[mode]), ends,
          [...card.svg.querySelectorAll("text")].filter((e) => getComputedStyle(e).fill === rgb(looks.subject.color[mode])).length > 0];
      };
      if (ours) await until(() => card.elk, gate.chartObservationMs);
      const empty = JSON.stringify(gate.marks[kind]) === "[0,0,0]";
      if (empty) await wait(gate.looksObservationMs);
      else await until(() => count()[0] + count()[1] > 0, gate.chartObservationMs);
      await wait(20);
      (shown[kind] ??= []).push(count().slice(0, 3));
      card.host.remove();
    }
    // A line without words has a length of its own, and the cross of a thick line is the larger.
    color(gate.modes[0]);
    const source = "flowchart LR\n a[one] -.-> b[two]\n b ==x c[three]\n c --x d[four]";
    const card = mount(gate.widths[0], gate.modes[0], true);
    card.draw(source, await native(source));
    body.append(card.host);
    card.host.scrollIntoView({ block: "center" });
    await until(() => card.elk, gate.chartObservationMs);
    const lines = [...card.svg.querySelectorAll("path[data-id]")];
    const length = lines[0].getTotalLength();
    const size = (line) => Number(card.svg.querySelector("#" + CSS.escape(/#(.*?)\)/.exec(line.getAttribute("marker-end"))[1])).getAttribute("markerWidth"));
    const crosses = [size(lines[1]), size(lines[2])];
    const wrong = Object.keys(marks).filter((kind) => shown[kind].some((one) => JSON.stringify(one) !== JSON.stringify(gate.marks[kind])));
    return { shown, wrong, length, crosses, passed: !wrong.length && length >= gate.leastLinePx && crosses[0] > crosses[1] };
  }

  async function streaming() {
    const width = gate.widths[0], mode = gate.modes[0], dark = gate.modes[1];
    const states = ["First", "Second", "Third", "Final"].map((name) =>
      "flowchart LR\n a[" + name + "] -->|next| b[Words]\n class a subject\n class b effect");
    color(mode);
    const stock = [];
    for (const code of states) stock.push(await native(code));
    const card = mount(width, mode, true);
    body.append(card.host);
    const intermediate = [];
    for (let i = 0; i < states.length; i++) {
      card.draw(states[i], stock[i]);
      if (i < states.length - 1) {
        await wait(gate.streamIntervalMs);
        intermediate.push(card.elk);
        // A partial fence can update the React prop while the page still
        // displays its last complete SVG.
        card.draw(states[i] + "\n unfinished[", stock[i]);
      }
    }
    const final = await until(() => card.elk);
    const exact = card.svg?.querySelector("g.node")?.textContent.includes("Final");
    const palette = (name) => getComputedStyle(card.svg.querySelector(
      "g.node." + name + " rect, g.node." + name + " path",
    )).fill;
    const lightFill = final ? [palette("subject"), palette("effect")] : [];
    color(dark);
    card.host.setAttribute(settings.modeAttribute, dark);
    // A theme change follows the app: the app paints its dark native SVG,
    // then we may replace that SVG, never by recoloring a stale one.
    card.draw(states.at(-1), await native(states.at(-1)));
    const darkDone = await until(() => card.elk);
    const darkFill = darkDone ? [palette("subject"), palette("effect")] : [];
    const expected = (mode) => ["subject", "effect"].map((name) => {
      const color = looks[name].fill[mode];
      const check = document.createElement("span");
      check.style.color = color;
      body.append(check);
      const rgb = getComputedStyle(check).color;
      check.remove();
      return rgb;
    });

    const plain = fixtures.find(({ name }) => name.startsWith("sequence-untouched")).text;
    const skipped = [
      plain,
      'flowchart LR\n a@{ shape: cyl, label: "store" } --> b',
      'flowchart LR\n a --> b\n %%{init: {}}%%',
      '---\nconfig:\n  theme: base\n---\nflowchart LR\n a --> b',
    ];
    const untouched = [];
    for (const source of skipped) {
      const original = await native(source);
      const control = mount(width, dark, true);
      const node = control.draw(source, original);
      body.append(control.host);
      untouched.push([control, node, node.outerHTML]);
    }
    await wait(gate.failureObservationMs);
    const kept = untouched.every(([control, node, markup]) => control.svg === node && node.outerHTML === markup);
    return { intermediate, final, lightFill, darkFill, excluded: untouched.length, kept,
      passed: intermediate.every((wasElk) => !wasElk) && final && exact && darkDone &&
        lightFill.join() === expected(mode).join() && darkFill.join() === expected(dark).join() && kept };
  }

  const visible = (card) => {
    const r = card.host.getBoundingClientRect();
    return r.top < innerHeight && r.bottom > 0 && r.left < innerWidth && r.right > 0;
  };
  const small = "flowchart LR\n a[Start] -->|next| b[Finish]";
  function band(card, index) {
    card.host.style.height = gate.cardHeight + "px";
    card.host.style.overflow = "hidden";
    card.host.style.marginBottom = "0";
    card.host.dataset.fixtureIndex = String(index);
    return card;
  }
  const records = (size, width, text, svg) => Array.from({ length: size }, (_, index) => {
    const card = band(mount(width, gate.modes[0], true), index);
    card.draw(text + "\n%% fixture-card-" + index, svg);
    return card;
  });

  function pulse() {
    let last = performance.now();
    const gaps = [], tasks = [];
    const timer = setInterval(() => {
      const now = performance.now();
      gaps.push(now - last);
      last = now;
    }, gate.heartbeatMs);
    const observer = new PerformanceObserver((list) => tasks.push(...list.getEntries().map((e) => e.duration)));
    observer.observe({ type: "longtask" });
    return () => {
      clearInterval(timer);
      observer.disconnect();
      return { gapMs: Math.round(Math.max(0, ...gaps)), longTaskMs: Math.round(Math.max(0, ...tasks)),
        samples: gaps.length };
    };
  }

  function grid() {
    const lines = ["flowchart TD"];
    const n = gate.gridSide;
    for (let row = 0; row < n; row++) for (let col = 0; col < n; col++) {
      const here = "cell" + row + "_" + col;
      if (row + 1 < n) lines.push(here + " --> cell" + (row + 1) + "_" + col);
      if (col + 1 < n) lines.push(here + " --> cell" + row + "_" + (col + 1));
    }
    return lines.join("\n");
  }

  async function checkpoint(name) {
    console.log("fixture-gc:" + name);
    await wait(gate.checkpointMs);
  }

  async function load() {
    const stock = action === "stock-load";
    const generous = action === "generous-load";
    const width = gate.widths[0];
    scrollTo(0, 0);
    color(gate.modes[0]);
    const text = grid();
    const largeSvg = await native(text), smallSvg = await native(small);
    const large = mount(width, gate.modes[0], true);
    const before = large.draw(text, largeSvg);
    const size = { nodes: before.querySelectorAll("g.node").length,
      edges: before.querySelectorAll("path[data-id]").length, characters: text.length };
    await waitFrame();
    await waitFrame();
    const stopGrid = pulse();
    body.append(large.host);
    if (generous) await until(() => large.elk);
    await wait(gate.loadObservationMs);
    const gridState = { ...size, ...stopGrid(), drawn: large.elk, kept: large.svg === before };
    body.replaceChildren();
    if (generous) return { grid: gridState, passed: gridState.drawn };

    await checkpoint("before");
    const batch = await (async () => {
      const cards = records(gate.batchCards, width, small, smallSvg);
      const stopBatch = pulse();
      body.append(...cards.map((c) => c.host));
      const first = cards.filter(visible);
      const center = innerHeight * settings.priorityAnchor;
      const priority = [...first].sort((a, b) => {
        const distance = (c) => {
          const r = c.host.getBoundingClientRect();
          return Math.abs((Math.max(0, r.top) + Math.min(innerHeight, r.bottom)) / 2 - center);
        };
        return distance(a) - distance(b);
      }).map((card) => Number(card.host.dataset.fixtureIndex));
      if (!stock) await until(() => first.every((card) => card.elk));
      await wait(gate.loadObservationMs);
      const batch = { ...stopBatch(), count: cards.length, first: priority,
        drawn: cards.flatMap((c, i) => c.elk ? [i] : []) };
      // Move straight to previously invisible cards. There must be no sweep
      // of the intervening offscreen cards.
      const last = cards.at(-1);
      last.host.scrollIntoView({ block: "end" });
      const second = cards.filter(visible);
      if (!stock) await until(() => second.every((card) => card.elk));
      batch.afterScroll = cards.flatMap((c, i) => c.elk ? [i] : []);
      batch.second = second.map((c) => Number(c.host.dataset.fixtureIndex));
      body.replaceChildren();
      scrollTo(0, 0);

      return batch;
    })();

    let churn = 0;
    for (let row = 0; row < gate.soakRounds; row++) {
      const next = records(gate.soakCards, width, small, smallSvg);
      body.append(...next.map((card) => card.host));
      if (!stock) {
        for (const target of [next[0], next.at(-1)]) {
          target.host.scrollIntoView({ block: "nearest" });
          const inView = next.filter(visible);
          await until(() => inView.every((card) => card.elk));
        }
      }
      churn += next.filter((card) => card.elk).length;
      body.replaceChildren();
      scrollTo(0, 0);
      await waitFrame();
    }
    await wait(settings.workerIdleMs + gate.checkpointMs);
    const firstSet = [...batch.first].sort((a, b) => a - b);
    const union = [...new Set([...firstSet, ...batch.second])].sort((a, b) => a - b);
    const queue = stock || (firstSet.join() === batch.drawn.join() && union.join() === batch.afterScroll.join());
    return { grid: gridState, batch, churn, queue, attached: document.querySelectorAll(settings.hostSelector).length,
      passed: gridState.kept && queue && (stock || churn === gate.soakRounds * gate.soakCards) };
  }

  async function limits() {
    color(gate.modes[0]);
    const width = gate.widths[0], output = [];
    const tooManyNodes = "flowchart LR\n" + Array.from({ length: settings.maxNodes + 1 }, (_, i) => "n" + i).join("\n");
    const edges = [];
    for (let i = 0; edges.length <= settings.config.maxEdges; i++) {
      for (let j = 0; j < gate.gridSide * 2 && edges.length <= settings.config.maxEdges; j++) {
        if (i !== j) edges.push("n" + i + " --> n" + j);
      }
    }
    const cases = [
      ["nodes", tooManyNodes], ["edges", "flowchart LR\n" + edges.join("\n")],
      ["characters", small + "\n%% " + "x".repeat(settings.config.maxTextSize)],
    ];
    for (const [name, source] of cases) {
      const nativeMarkup = await native(source);
      const card = mount(width, gate.modes[0], true);
      const old = card.draw(source, nativeMarkup);
      const markup = old.outerHTML;
      body.replaceChildren(card.host);
      await wait(gate.failureObservationMs);
      output.push({ name, kept: card.svg === old && old.outerHTML === markup,
        nodes: old.querySelectorAll("g.node").length, edges: old.querySelectorAll("path[data-id]").length,
        characters: source.length });
    }
    return { cases: output, passed: output.every((item) => item.kept) &&
      output[0].nodes > settings.maxNodes && output[1].edges > settings.config.maxEdges &&
      output[2].characters > settings.config.maxTextSize };
  }

  async function stopped() {
    color(gate.modes[0]);
    const width = gate.widths[0], markup = await native(small);
    const cases = [];
    for (const type of ["fixtureSpin", "fixturePending"]) {
      const following = mount(width, gate.modes[0], true);
      following.draw(small, markup);
      following.host.style.cssText += ";position:absolute;top:14px";
      const hanging = mount(width, gate.modes[0], true);
      const old = hanging.draw(small + "\n%% " + type, markup);
      hanging.host.style.cssText += ";position:absolute;top:" + (innerHeight / 2 - 25) + "px";
      const stopPulse = pulse();
      body.replaceChildren(following.host, hanging.host);
      const continued = await until(() => following.elk);
      cases.push({ type, continued, same: hanging.svg === old, ...stopPulse() });
      body.replaceChildren();
      await waitFrame();
    }
    return { cases, passed: cases.every((test) => test.continued && test.same) };
  }

  // Stand-ins for what Claude's page holds: the session's own function and
  // folder, a document in a pane, the app's link to a file, a page in the preview.
  async function links() {
    const opened = window.openedFiles = [], spoken = window.spokenLinks = [];
    const key = settings.fiberPrefix + "gate", kind = {};
    const scope = { [settings.links.opener]: (...args) => opened.push(["session", ...args]),
      [settings.links.resolver]: { toAbs: (name) => name.startsWith("/") ? name : "/home/gate/work/" + name } };
    const join = (parent, memoizedProps, type) => {
      const fiber = { memoizedProps, type, return: parent, child: null, sibling: null };
      if (parent) { fiber.sibling = parent.child; parent.child = fiber; }
      return fiber;
    };
    const root = join(null, {});
    root.stateNode = { current: root };
    const session = join(root, { value: scope });
    const chat = join(session, { value: scope[settings.links.opener] }, kind);
    const pane = join(root, { file: { filePath: "/home/gate/work/flows/a/psychic/page.md" } });
    const paneOpener = join(pane, { value: (...args) => opened.push(["pane", ...args]) }, kind);
    const app = document.createElement("span");
    app.dataset.testid = "file-ref-link";
    app.textContent = "the app's own link";
    app.onclick = () => opened.push(["link"]);
    app[key] = join(join(chat, { fileRef: { path: "flows/a/linked.md" } }), {});
    body.append(app);
    // A session only shown here: its page has no folder, but shortens its paths.
    const work = "/home/gate/work/", away = join(null, {});
    away.stateNode = { current: away };
    const distant = join(away, { value: { [settings.links.opener]: (...args) => opened.push(["distant", ...args]), [settings.links.resolver]: null,
      [settings.links.shortener]: (name) => name.startsWith(work) ? name.slice(work.length) : name } });
    const source = (lines) => "flowchart LR\n a[one] -->|a few words| b[two]\n b --> c([three])\n c --o d[four]\n" + lines.join("\n");
    const cards = [];
    for (const [name, parent, lines] of [
      ["chat", chat, ['click a "flows/a/one.md"', 'click b "https://layout-probe.invalid/two?x=1"', 'click c "flows/a/linked.md"', 'click d "../outside.md"']],
      ["pane", paneOpener, ['click a "../spiritual/one.md"', 'click b "/etc/passwd"', 'click c "file:///home/gate/work/three.md"', 'click d "../../../../outside.md"']],
      ["distant", distant, ['click a "flows/a/one.md"', 'click b "/home/gate/work/flows/two.md"', 'click c "../outside.md"', 'click d "/etc/passwd"']],
      ["nowhere", null, ['click a "flows/a/one.md"', 'click b "javascript:alert(1)"', 'click c "https://name:word@layout-probe.invalid/"', 'click d "claude://code/new"']],
    ]) {
      color(gate.modes[1]);
      const card = mount(gate.widths[0], gate.modes[1], true);
      card.draw(source(lines), await native(source(lines)));
      const own = join(parent, { code: source(lines) });
      card.host[key] = { return: own };
      body.append(card.host);
      cards.push([name, card, await until(() => card.elk)]);
    }
    const state = fixtures.find(({ name }) => name.startsWith("state-link")).text;
    const linked = mount(gate.widths[0], gate.modes[1], true);
    linked.draw(state, await native(state));
    linked.host[key] = { return: join(chat, { code: state }) };
    body.append(linked.host);
    linked.host.scrollIntoView({ block: "center" });
    cards.push(["state", linked, await until(() => linked.elk)]);
    // The second page is in a chat popped out to a window of its own. This
    // window's script hears it all the same, as Claude's does.
    const popped = window.open(gate.popout.blank, gate.popout.thread);
    await until(() => popped.document.body);
    const frames = {};
    for (const [name, page, view] of [["frame", pane, window],
      ["popped", join(distant, { file: { filePath: "flows/a/psychic/page.md" } }), popped]]) {
      const frame = frames[name] = view.document.createElement("iframe");
      frame.name = "sandbox-key:" + name;
      frame.src = gate.origin + "/criomos-elk-frame";
      frame.style.cssText = "width:300px;height:60px";
      frame[key] = join(page, { content: '<svg><a href="../../b/seven.md"></a></svg><a href="https://layout-probe.invalid/eight"></a>' });
      (view === window ? body : view.document.body).append(frame);
      await new Promise((done) => { frame.onload = done; });
      view.addEventListener("message", ({ data }) => spoken.push(data.payload?.href));
      const { port1, port2 } = new MessageChannel();
      port1.onmessage = ({ data }) => spoken.push(data.payload?.href);
      frame.contentWindow.postMessage("port", "*", [port2]);
    }
    // Claude's expanded view: a copy, elsewhere in its tree, in a part that takes
    // a press to itself so that it can be dragged. One outlasts its chart, and
    // stands beside the chat in the window of its own.
    const expanded = {};
    for (const page of [document, popped.document]) page.addEventListener("keydown", ({ key }) => opened.push(["key", key]));
    window.expand = (index, chartStays) => {
      const page = chartStays ? document : popped.document;
      const view = page.createElement("div"), stage = page.createElement("div");
      view.append(stage);
      view.onpointerdown = (event) => { if (event.target !== view) view.setPointerCapture(event.pointerId); };
      const svg = cards[index][1].svg.cloneNode(true);
      stage.attachShadow({ mode: "open" }).append(svg);
      if (chartStays) view.setAttribute("role", "dialog");
      expanded[index] = [null, { svg }];
      (chartStays ? body : page.body).append(view);
      if (!chartStays) cards[index][1].host.remove();
    };
    window.pressPoint = (index, name, box, inCopy) => {
      const node = box === undefined ? frames[index] :
        [...(inCopy ? expanded : cards)[index][1].svg.querySelectorAll("g.node")].find((g) => g.textContent.trim() === box);
      node.scrollIntoView({ block: "center" });
      const r = node.getBoundingClientRect();
      return { x: Math.round(r.x + r.width * (name ?? 0.5)), y: Math.round(r.y + r.height / 2) };
    };
    window.pressByScript = () => void cards[0][1].svg.querySelector("a[role=link]").dispatchEvent(new MouseEvent("click", { bubbles: true }));
    const shown = (svg) => [...svg.querySelectorAll("g.node")].filter((node) => node.closest("a"))
      .map((node) => node.textContent.trim() + (getComputedStyle(node.querySelector("tspan") ?? node.querySelector("text")).fill)).join(" ");
    const sameInk = shown(cards[0][1].svg).startsWith(shown(linked.svg)) && shown(linked.svg).length > 0;
    const outlines = cards.every(([, { svg }]) => [...svg.querySelectorAll("path")].every((path) => path.hasAttribute("d")));
    const round = cards.every(([, { svg }]) => [...svg.querySelectorAll("marker circle")].every((circle) =>
      2 * circle.r.baseVal.value + parseFloat(getComputedStyle(circle).strokeWidth) <= circle.closest("marker").viewBox.baseVal.width));
    // Where the words stand, the line is not painted.
    const cut = cards.every(([, { svg }]) => {
      const clip = svg.getElementById(/#([^")]+)/.exec(svg.querySelector("g.edgePaths").getAttribute("clip-path"))[1]).firstChild;
      const words = [...svg.querySelectorAll("g.edgeLabel")].find((label) => label.textContent.trim()).getBoundingClientRect();
      const at = new DOMPoint(words.x + words.width / 2, words.y + words.height / 2).matrixTransform(svg.getScreenCTM().inverse());
      const beside = new DOMPoint(words.x - 8, words.y + words.height / 2).matrixTransform(svg.getScreenCTM().inverse());
      return !clip.isPointInFill(at) && clip.isPointInFill(beside);
    });
    const apart = cards.every(([, { svg }]) => {
      const boxes = [...svg.querySelectorAll("g.node")].map((node) => node.getBoundingClientRect());
      return boxes.every((a, i) => boxes.slice(i + 1).every((b) => a.right < b.left || b.right < a.left || a.bottom < b.top || b.bottom < a.top));
    });
    return { apart, drawn: cards.map(([, , done]) => done), shown: cards.map(([, { svg }]) => shown(svg)), outlines, round, cut,
      circles: cards[0][1].svg.querySelectorAll("marker circle").length, passed: sameInk && cards.every(([, , done]) => done) && outlines && round && cut && apart };
  }
  const sample = fixtures.find(({ name }) => name === "chart-1.mmd").text;
  if (action === "corpus") return corpus();
  if (["load", "stock-load", "generous-load"].includes(action)) return load();
  if (action === "words") return words();
  if (action === "looks") return classes();
  if (action === "marks") return marked();
  if (action === "limits") return limits();
  if (action === "stopped") return stopped();
  if (action === "link") return links();
  if (action === "streaming") return streaming();
  color(gate.modes[0]);
  const nativeSample = await native(sample);
  let warm = null;
  if (action === "warm-handoff") {
    const primer = mount(gate.widths[0], gate.modes[0], true);
    primer.draw(sample, nativeSample);
    body.append(primer.host);
    warm = await until(() => primer.elk);
    body.replaceChildren();
  }
  const card = mount(gate.widths[0], gate.modes[0], action !== "no-source");
  const old = card.draw(sample, nativeSample);
  const markup = old.outerHTML;
  const below = document.createElement("p");
  below.textContent = "Text immediately below the diagram";
  body.append(card.host, below);
  if (action === "handoff" || action === "warm-handoff") {
    const timing = frames(card, below);
    const drawn = await until(() => card.elk);
    await waitFrame();
    const notice = timing();
    return { notice, warm, passed: drawn && notice.blankFrames === 0 && warm !== false };
  }
  await wait(gate.failureObservationMs);
  const same = card.svg === old && card.svg.outerHTML === markup;
  return { same, replaced: card.elk, passed: same && !card.elk };
};
