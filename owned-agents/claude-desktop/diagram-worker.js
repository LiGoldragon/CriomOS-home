(settings, drawing, loadEngine) => {
  const policy = document.createElement("meta");
  policy.httpEquiv = "Content-Security-Policy";
  policy.content = settings.workerCsp;
  document.head.append(policy);
  globalThis[settings.words.whileDrawing] = true;
  // A line without words is laid as long as one whose words are this small.
  globalThis[settings.lines.least] = settings.lines.bare;
  const engine = loadEngine();
  let violations = 0;
  document.addEventListener("securitypolicyviolation", () => { violations++; });

  const states = settings.states;
  const stateSource = new RegExp(settings.stateSource);
  function prepareGraph(group) {
    if (!group.children) return;
    // A note group is invisible. Its title repeats the entire note, on
    // one line. Only the visible, wrapped note needs room in the layout.
    if (group.shape === states.noteGroup) {
      group.labels = [];
      delete group.labelData;
      delete group.layoutOptions[states.minimum];
    }
    Object.assign(group.layoutOptions, states.layout);
    for (const child of group.children) prepareGraph(child);
  }
  function configure(mode, state) {
    const palette = states.theme[mode];
    globalThis.criomosStateGraph = state ? { arrange: prepareGraph, width: states.config.wrappingWidth } : undefined;
    engine.initialize({
      ...settings.config,
      ...(state && { state: states.config }),
      themeVariables: { ...settings.modes[mode].themeVariables, fontFamily: settings.config.fontFamily,
        ...(state && { compositeBackground: palette.ground, compositeTitleBackground: palette.card,
          primaryColor: palette.card, tertiaryColor: palette.ground, noteBkgColor: palette.note,
          noteBorderColor: palette.edge, noteTextColor: palette.ink, stateLabelColor: palette.ink }) },
    });
  }
  function finishStates(svg, mode) {
    const paint = states.theme[mode];
    for (const [selector, color] of [[states.frame, paint.ground], [states.band, paint.card]]) {
      for (const rect of svg.querySelectorAll(selector)) rect.style.setProperty("fill", color, "important");
    }
    // Mermaid places plain SVG rows at the left of the widest measured
    // row. Keep that measured box and share the difference on both sides.
    for (const text of svg.querySelectorAll(states.label)) {
      const rows = [...text.querySelectorAll(states.row)];
      const width = text.getBBox().width;
      for (const row of rows) row.setAttribute("x", (width - row.getComputedTextLength()) / 2);
    }
  }
  // A cross is drawn for a thin line. On a thick one it gets a larger one.
  function clearCrosses(svg) {
    const { thick, ends, cross, grown } = settings.lines;
    for (const line of svg.querySelectorAll(thick)) for (const end of ends) {
      const id = /#([^"')]+)["']?\)$/.exec(line.getAttribute(end) ?? "")?.[1];
      const marker = id && svg.querySelector("#" + CSS.escape(id));
      if (!marker?.classList.contains(cross)) continue;
      const large = id + "-thick";
      if (!svg.querySelector("#" + CSS.escape(large))) {
        const own = marker.cloneNode(true);
        own.id = large;
        for (const size of ["markerWidth", "markerHeight"]) own.setAttribute(size, grown * own.getAttribute(size));
        marker.after(own);
      }
      line.setAttribute(end, "url(#" + large + ")");
    }
  }
  globalThis.criomosLayout = async ({ source, mode, id }) => {
    const before = violations;
    const staging = document.createElement("div");
    document.body.replaceChildren(staging);
    try {
      configure(mode, stateSource.test(source));
      const diagram = await engine.mermaidAPI.getDiagramFromText(source);
      const db = diagram.db;
      const graph = db.getVertices ? { nodes: db.getVertices(), edges: db.getEdges() } : db.getData();
      const nodes = graph.nodes.size ?? graph.nodes.length;
      const edges = graph.edges.length;
      if (!Number.isInteger(nodes) || nodes > settings.maxNodes || edges > settings.config.maxEdges) {
        return { kind: "size" };
      }
      const chartId = settings.renderPrefix + id;
      const { svg } = await engine.render(chartId, source, staging);
      if (new TextEncoder().encode(svg).length > settings.maxOutputBytes) return { kind: "size" };
      const next = new DOMParser().parseFromString(svg, "image/svg+xml").documentElement;
      if (next.localName !== "svg") return { kind: "drawing differs" };
      const mounted = document.importNode(next, true);
      staging.replaceChildren(mounted);
      // SVG ids are replaced at the boundary. Keep the state name for
      // declarations such as "class Waiting luna" after that replacement.
      if (mounted.getAttribute("aria-roledescription") === settings.stateRole) {
        finishStates(mounted, mode);
        for (const node of mounted.querySelectorAll(settings.marks.items.node.each)) {
          const name = new RegExp(settings.marks.items.node.names[0].take).exec(node.id)?.[1];
          if (name) node.setAttribute("data-id", name);
        }
      } else {
        // A connector can replace a frame's classes. Keep its source name
        // so the class declaration still finds it after SVG ids change.
        const prefix = chartId + "-";
        for (const frame of mounted.querySelectorAll(settings.marks.items.frame.each)) {
          if (frame.id.startsWith(prefix)) frame.setAttribute("data-id", frame.id.slice(prefix.length));
        }
      }
      clearCrosses(mounted);
      const value = drawing.encode(mounted, id);
      if (new TextEncoder().encode(JSON.stringify(value)).length > settings.maxOutputBytes) return { kind: "size" };
      // Policy violation events are delivered asynchronously.
      await new Promise((done) => setTimeout(done, 0));
      return violations === before ? { kind: "drawn", value } : { kind: "resource" };
    } catch {
      return { kind: violations === before ? "render failed" : "resource" };
    } finally {
      staging.remove();
    }
  };
  return true;
}
