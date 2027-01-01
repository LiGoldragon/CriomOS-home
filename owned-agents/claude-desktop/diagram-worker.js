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

  const configure = (mode) => engine.initialize({
    ...settings.config,
    themeVariables: { ...settings.modes[mode].themeVariables, fontFamily: settings.config.fontFamily },
  });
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
      configure(mode);
      const diagram = await engine.mermaidAPI.getDiagramFromText(source);
      const nodes = diagram.db.getVertices().size;
      const edges = diagram.db.getEdges().length;
      if (!Number.isInteger(nodes) || nodes > settings.maxNodes || edges > settings.config.maxEdges) {
        return { kind: "size" };
      }
      const { svg } = await engine.render("criomos-elk-" + id, source, staging);
      if (new TextEncoder().encode(svg).length > settings.maxOutputBytes) return { kind: "size" };
      const next = new DOMParser().parseFromString(svg, "image/svg+xml").documentElement;
      if (next.localName !== "svg") return { kind: "drawing differs" };
      const mounted = document.importNode(next, true);
      staging.replaceChildren(mounted);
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
