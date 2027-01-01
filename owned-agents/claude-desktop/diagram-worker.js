(settings, drawing, loadEngine) => {
  const policy = document.createElement("meta");
  policy.httpEquiv = "Content-Security-Policy";
  policy.content = settings.workerCsp;
  document.head.append(policy);
  globalThis[settings.words.whileDrawing] = true;
  const engine = loadEngine();
  let violations = 0;
  document.addEventListener("securitypolicyviolation", () => { violations++; });

  const configure = (mode) => engine.initialize({
    ...settings.config,
    themeVariables: { ...settings.modes[mode].themeVariables, fontFamily: settings.config.fontFamily },
  });
  function palette(source, definitions) {
    const declared = [...source.matchAll(/^\s*classDef\s+(\S+)/gm)]
      .flatMap((entry) => entry[1].split(","));
    return Object.entries(definitions).filter(([name]) => !declared.includes(name))
      .map(([name, style]) => "\nclassDef " + name + " " + style).join("");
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
      const { svg } = await engine.render("criomos-elk-" + id,
        source + palette(source, settings.modes[mode].classes), staging);
      if (new TextEncoder().encode(svg).length > settings.maxOutputBytes) return { kind: "size" };
      const next = new DOMParser().parseFromString(svg, "image/svg+xml").documentElement;
      if (next.localName !== "svg") return { kind: "drawing differs" };
      const mounted = document.importNode(next, true);
      staging.replaceChildren(mounted);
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
