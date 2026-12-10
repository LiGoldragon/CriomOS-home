// Renders every fixture the way claude.ai's Markdown renderer mounts a
// diagram, once in a host the preload treats and once in a control host it
// does not, at each width; then measures both with its own oracle.
window.runGate = async ({ gate, separation, fixtures }) => {
  mermaid.initialize(gate.mermaid);
  const mount = (svg, width, treated) => {
    const host = document.createElement("div");
    if (treated) host.setAttribute("data-mermaid", "light");
    host.style.width = `${width}px`;
    document.body.append(host);
    const shadow = host.attachShadow({ mode: "open" });
    const style = document.createElement("style");
    style.textContent = gate.hostStyle;
    const frame = document.createElement("div");
    shadow.append(style, frame);
    frame.innerHTML = svg;
    return frame.querySelector("svg");
  };
  const intersect = (a, b) =>
    Math.min(a.right, b.right) - Math.max(a.left, b.left) > 0 &&
    Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > 0;
  const boxes = (svg, selector) =>
    [...svg.querySelectorAll(selector)]
      .map((element) => element.getBoundingClientRect())
      .filter((box) => box.width > 0 && box.height > 0);
  const measure = (svg) => {
    const labels = boxes(svg, gate.oracle.labels);
    const nodes = boxes(svg, gate.oracle.nodes);
    let labelPairs = 0;
    let labelsOnNodes = 0;
    labels.forEach((label, index) => {
      labelPairs += labels.slice(index + 1).filter((other) => intersect(label, other)).length;
      labelsOnNodes += nodes.filter((node) => intersect(label, node)).length;
    });
    return { labelPairs, labelsOnNodes };
  };
  const arrows = (root) =>
    [...root.querySelectorAll(gate.oracle.arrows)].map((arrow) => [arrow.getAttribute("data-id"), arrow.getAttribute("d")]);

  // The treated chart as drawn, apart from the mark the preload leaves on it.
  const unmarked = (svg) => {
    const copy = svg.cloneNode(true);
    copy.removeAttribute(separation.marker);
    return new XMLSerializer().serializeToString(copy);
  };

  const cases = [];
  let serial = 0;
  for (const fixture of fixtures) {
    const { svg } = await mermaid.render(`gate-${serial++}`, fixture.text);
    const drawn = new DOMParser().parseFromString(svg, "image/svg+xml").documentElement;
    for (const width of gate.widths) {
      cases.push({
        name: fixture.name,
        width,
        flowchart: drawn.matches(separation.chartSelector),
        drawnArrows: JSON.stringify(arrows(drawn)),
        control: mount(svg, width, false),
        treated: mount(svg, width, true),
      });
    }
  }

  const deadline = performance.now() + gate.settleTimeoutMs;
  const settled = () => cases.every((item) => !item.flowchart || item.treated.hasAttribute(separation.marker));
  while (!settled() && performance.now() < deadline) await new Promise(requestAnimationFrame);

  const results = cases.map((item) => {
    const before = measure(item.control);
    const after = measure(item.treated);
    const result = {
      name: item.name,
      width: item.width,
      flowchart: item.flowchart,
      marked: item.treated.getAttribute(separation.marker),
      labelPairsBefore: before.labelPairs,
      labelPairsAfter: after.labelPairs,
      labelsOnNodesBefore: before.labelsOnNodes,
      labelsOnNodesAfter: after.labelsOnNodes,
      leaders: item.treated.querySelectorAll(`.${separation.leaderClass}`).length,
      arrowsUnchanged: JSON.stringify(arrows(item.treated)) === item.drawnArrows,
      controlUntouched: !item.control.hasAttribute(separation.marker),
      unchanged: unmarked(item.treated) === unmarked(item.control),
    };
    result.passed = item.flowchart
      ? result.marked === separation.version &&
        result.labelPairsAfter === 0 &&
        result.labelsOnNodesAfter <= result.labelsOnNodesBefore &&
        result.arrowsUnchanged &&
        result.controlUntouched &&
        (result.labelPairsBefore > 0 || result.unchanged)
      : result.marked === null && result.controlUntouched && result.unchanged;
    return result;
  });
  const collidingBefore = results.reduce((sum, result) => sum + result.labelPairsBefore, 0);
  return {
    version: separation.version,
    widths: gate.widths,
    collidingBefore,
    collidingAfter: results.reduce((sum, result) => sum + result.labelPairsAfter, 0),
    passed: collidingBefore > 0 && results.every((result) => result.passed),
    results,
  };
};
