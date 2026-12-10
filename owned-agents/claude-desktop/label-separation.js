// Separates edge labels that Mermaid's Dagre layout drew over each other in
// a flowchart. Only a colliding label moves: along its own arrow first, then
// to a clear margin with a leader line back to the arrow. Arrows, nodes and
// every SVG that is not a recognised flowchart are left as drawn. The package
// appends this to the main-view preload, called with label-separation.json.
(settings) => {
  if (process.isMainFrame === false) return;
  if (!settings.origins.includes(window.location.origin)) return;

  const svgNamespace = "http://www.w3.org/2000/svg";
  const offered = new WeakSet();
  const watchedHosts = new WeakSet();
  const watchedShadows = new WeakSet();

  // Two boxes collide when they overlap; a new place keeps the gap as well.
  const overlap = (first, second, gap) =>
    first.left < second.right + gap &&
    second.left < first.right + gap &&
    first.top < second.bottom + gap &&
    second.top < first.bottom + gap;

  const boxAround = (center, width, height) => ({
    left: center.x - width / 2,
    right: center.x + width / 2,
    top: center.y - height / 2,
    bottom: center.y + height / 2,
  });

  const separate = (svg) => {
    if (svg.hasAttribute(settings.marker)) return;
    svg.setAttribute(settings.marker, settings.version);
    const svgToScreen = svg.getScreenCTM();
    if (!svgToScreen) return;
    const screenToSvg = svgToScreen.inverse();
    const toSvg = (element) => {
      const elementToScreen = element.getScreenCTM();
      return elementToScreen ? screenToSvg.multiply(elementToScreen) : null;
    };
    const boxOf = (element) => {
      const matrix = toSvg(element);
      const bounds = element.getBBox();
      if (!matrix || (bounds.width === 0 && bounds.height === 0)) return null;
      const corners = [
        [bounds.x, bounds.y],
        [bounds.x + bounds.width, bounds.y],
        [bounds.x, bounds.y + bounds.height],
        [bounds.x + bounds.width, bounds.y + bounds.height],
      ].map(([x, y]) => new DOMPoint(x, y).matrixTransform(matrix));
      const xs = corners.map((corner) => corner.x);
      const ys = corners.map((corner) => corner.y);
      return {
        left: Math.min(...xs),
        right: Math.max(...xs),
        top: Math.min(...ys),
        bottom: Math.max(...ys),
      };
    };
    const centerOf = (box) => ({ x: (box.left + box.right) / 2, y: (box.top + box.bottom) / 2 });

    const arrows = new Map();
    for (const arrow of svg.querySelectorAll(settings.arrowSelector)) {
      const identity = arrow.getAttribute(settings.identityAttribute);
      if (!arrows.has(identity)) arrows.set(identity, arrow);
    }
    const labels = [];
    for (const element of svg.querySelectorAll(settings.labelSelector)) {
      const box = boxOf(element);
      if (!box) continue;
      const identity = element.querySelector(settings.labelIdentitySelector)?.getAttribute(settings.identityAttribute);
      labels.push({ element, box, arrow: arrows.get(identity) ?? null });
    }
    const obstacles = [...svg.querySelectorAll(settings.obstacleSelector)].map(boxOf).filter(Boolean);

    const arrowPoint = (arrow, stop) => {
      const matrix = toSvg(arrow);
      if (!matrix) return null;
      return arrow.getPointAtLength(arrow.getTotalLength() * stop).matrixTransform(matrix);
    };
    const move = (label, center) => {
      const parentToSvg = toSvg(label.element.parentNode);
      if (!parentToSvg) return;
      const svgToParent = parentToSvg.inverse();
      const from = new DOMPoint(centerOf(label.box).x, centerOf(label.box).y).matrixTransform(svgToParent);
      const to = new DOMPoint(center.x, center.y).matrixTransform(svgToParent);
      const own = label.element.transform.baseVal.consolidate()?.matrix ?? new DOMMatrix();
      const shifted = new DOMMatrix([own.a, own.b, own.c, own.d, own.e + to.x - from.x, own.f + to.y - from.y]);
      label.element.setAttribute(
        "transform",
        shifted.a === 1 && shifted.b === 0 && shifted.c === 0 && shifted.d === 1
          ? `translate(${shifted.e}, ${shifted.f})`
          : `matrix(${shifted.a} ${shifted.b} ${shifted.c} ${shifted.d} ${shifted.e} ${shifted.f})`,
      );
      label.box = boxAround(center, label.box.right - label.box.left, label.box.bottom - label.box.top);
    };

    const settled = [];
    const stranded = [];
    for (const label of labels) {
      if (!settled.some((other) => overlap(other.box, label.box, 0))) {
        settled.push(label);
        continue;
      }
      const width = label.box.right - label.box.left;
      const height = label.box.bottom - label.box.top;
      const clear = (box) =>
        !labels.some((other) => other !== label && overlap(other.box, box, settings.gap)) &&
        !obstacles.some((obstacle) => overlap(obstacle, box, settings.gap));
      // On its arrow, or beside it touching it, nearest to where it was drawn.
      const origin = centerOf(label.box);
      const beside = [
        [0, 0],
        [width / 2 + settings.gap, 0],
        [-(width / 2 + settings.gap), 0],
        [0, height / 2 + settings.gap],
        [0, -(height / 2 + settings.gap)],
      ];
      const place = label.arrow
        ? settings.arrowStops
            .map((stop) => arrowPoint(label.arrow, stop))
            .filter(Boolean)
            .flatMap((point) => beside.map(([x, y]) => ({ x: point.x + x, y: point.y + y })))
            .sort((first, second) => Math.hypot(first.x - origin.x, first.y - origin.y) - Math.hypot(second.x - origin.x, second.y - origin.y))
            .find((point) => clear(boxAround(point, width, height)))
        : undefined;
      if (place) move(label, place);
      else stranded.push(label);
      settled.push(label);
    }
    if (stranded.length === 0) return;

    // A label with no clear place by its arrow goes to the margin on the
    // side of the chart nearer its arrow, with a leader line back to it.
    const content = svg.getBBox();
    const middle = content.x + content.width / 2;
    const floors = { left: -Infinity, right: -Infinity };
    const leaders = stranded
      .map((label) => {
        const center = centerOf(label.box);
        return { label, anchor: (label.arrow && arrowPoint(label.arrow, settings.leaderStop)) ?? new DOMPoint(center.x, center.y) };
      })
      .sort((first, second) => first.anchor.y - second.anchor.y)
      .map(({ label, anchor }) => {
        const width = label.box.right - label.box.left;
        const height = label.box.bottom - label.box.top;
        const side = anchor.x < middle ? "left" : "right";
        const top = Math.max(anchor.y - height / 2, floors[side] + settings.gap);
        floors[side] = top + height;
        const x = side === "left"
          ? content.x - settings.marginGap - width / 2
          : content.x + content.width + settings.marginGap + width / 2;
        move(label, { x, y: top + height / 2 });
        const leader = document.createElementNS(svgNamespace, "path");
        const end = side === "left" ? label.box.right : label.box.left;
        leader.setAttribute("class", settings.leaderClass);
        leader.setAttribute("d", `M ${anchor.x} ${anchor.y} L ${end} ${top + height / 2}`);
        leader.setAttribute("fill", "none");
        leader.setAttribute("stroke", getComputedStyle(label.arrow ?? label.element).stroke);
        leader.setAttribute("stroke-width", String(settings.leaderWidth));
        leader.setAttribute("stroke-dasharray", settings.leaderDash);
        return { leader, label };
      });
    for (const { leader, label } of leaders) {
      let layer = label.element;
      while (layer.parentNode !== svg) layer = layer.parentNode;
      svg.insertBefore(leader, layer);
    }

    const view = svg.viewBox.baseVal;
    if (!view || view.width === 0) return;
    const reach = (edge, pick, extent) => pick(edge, ...stranded.map(extent));
    const left = reach(view.x, Math.min, (label) => label.box.left - settings.marginGap);
    const top = reach(view.y, Math.min, (label) => label.box.top - settings.marginGap);
    const right = reach(view.x + view.width, Math.max, (label) => label.box.right + settings.marginGap);
    const bottom = reach(view.y + view.height, Math.max, (label) => label.box.bottom + settings.marginGap);
    const scale = (right - left) / view.width;
    svg.setAttribute("viewBox", `${left} ${top} ${right - left} ${bottom - top}`);
    const maxWidth = parseFloat(svg.style.maxWidth);
    if (svg.style.maxWidth.endsWith("px") && maxWidth > 0) svg.style.maxWidth = `${maxWidth * scale}px`;
    const width = svg.getAttribute("width");
    if (width && /^[0-9.]+$/.test(width)) svg.setAttribute("width", String(parseFloat(width) * scale));
  };

  const sizes = new ResizeObserver((entries) => {
    for (const entry of entries) {
      if (entry.contentRect.width === 0 || entry.contentRect.height === 0) continue;
      sizes.unobserve(entry.target);
      try {
        separate(entry.target);
      } catch (error) {
        console.warn(`label separation ${settings.version}:`, error);
      }
    }
  });
  const offer = (svg) => {
    if (offered.has(svg) || svg.hasAttribute(settings.marker)) return;
    offered.add(svg);
    sizes.observe(svg);
  };
  const scanShadow = (root) => {
    for (const svg of root.querySelectorAll(settings.chartSelector)) offer(svg);
  };
  const shadowChanges = new MutationObserver((records) => {
    for (const record of records) scanShadow(record.target);
  });
  const watchShadow = (host) => {
    const shadow = host.shadowRoot;
    if (!shadow || watchedShadows.has(shadow)) return;
    watchedShadows.add(shadow);
    shadowChanges.observe(shadow, { childList: true, subtree: true });
    scanShadow(shadow);
  };
  // A host may receive its shadow root after it is inserted; the chart
  // arriving inside it resizes the host, which is when it is looked at again.
  const hostSizes = new ResizeObserver((entries) => {
    for (const entry of entries) watchShadow(entry.target);
  });
  const watchHost = (host) => {
    if (watchedHosts.has(host)) return;
    watchedHosts.add(host);
    hostSizes.observe(host);
    watchShadow(host);
  };
  const scanDocument = (node) => {
    if (node.nodeType !== Node.ELEMENT_NODE) return;
    if (node.matches(settings.hostSelector)) watchHost(node);
    for (const host of node.querySelectorAll(settings.hostSelector)) watchHost(host);
  };
  new MutationObserver((records) => {
    for (const record of records) for (const node of record.addedNodes) scanDocument(node);
  }).observe(document, { childList: true, subtree: true });
  if (document.documentElement) scanDocument(document.documentElement);
}
