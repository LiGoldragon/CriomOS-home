(settings, drawing, marks) => {
  const records = new WeakMap();
  const visible = new Set();
  const start = new RegExp(settings.sourceStart);
  const excluded = settings.leaveSource.map((pattern) => new RegExp(pattern, "im"));
  const report = (reason) => console.debug(settings.worldName + ": " + reason);
  let sequence = 0, timer, scheduled = Infinity, running = false;

  const modeOf = (host) => host.getAttribute(settings.modeAttribute);
  const chartOf = (host) => host.shadowRoot?.querySelector(settings.chartSelector);
  function range(host) {
    const r = host.getBoundingClientRect();
    if (!(r.bottom > 0 && r.top < innerHeight && r.right > 0 && r.left < innerWidth &&
          r.width > 0 && r.height > 0)) return null;
    return host.checkVisibility?.({ opacityProperty: true, visibilityProperty: true, contentVisibilityAuto: true })
      === false ? null : r;
  }
  const current = ({ host, old, mode }) => host.isConnected && visible.has(host) &&
    document.visibilityState === "visible" && range(host) && chartOf(host) === old &&
    modeOf(host) === mode && !old.hasAttribute(settings.marker);

  async function ask(host, attribute, question) {
    const ticket = String(++sequence);
    host.setAttribute(attribute, ticket);
    let timer;
    try {
      return await Promise.race([question(ticket), new Promise((resolve) => {
        timer = setTimeout(() => resolve(null), settings.sourceReadMs);
      })]);
    } finally {
      clearTimeout(timer);
      if (host.getAttribute(attribute) === ticket) host.removeAttribute(attribute);
    }
  }
  const sourceOf = (host) => ask(host, settings.sourceTicket, (ticket) => globalThis[settings.bridge](ticket));

  const reach = (host, drawing, file, open) => ask(host, settings.links.ticket,
    (ticket) => globalThis[settings.links.bridge](ticket, drawing, file, open));

  // A box that opens something says so by its words; one that could open
  // nothing from here stays a plain box.
  async function join(host, svg, mode) {
    const { links } = settings, name = crypto.randomUUID();
    svg.setAttribute(links.drawing, name);
    for (const link of [...svg.querySelectorAll("a")]) {
      const file = link.getAttribute(links.file);
      if (!link.hasAttribute("href") && (file === null || await reach(host, name, file, false) !== true)) {
        // The engine has given the link the place of the box.
        const plain = document.createElementNS(svg.namespaceURI, "g");
        for (const { name, value } of link.attributes) if (name !== links.file) plain.setAttribute(name, value);
        plain.append(...link.childNodes);
        link.replaceWith(plain);
        continue;
      }
      link.style.cursor = "pointer";
      for (const words of link.querySelectorAll("text, tspan")) {
        words.setAttribute("fill", links.color[mode]);
        words.style.textDecoration = "underline";
      }
      if (link.hasAttribute("href")) {
        // As the app's own links: the window it asks for goes to the browser.
        link.setAttribute("target", "_blank");
        link.setAttribute("rel", "noopener noreferrer");
        continue;
      }
      link.setAttribute("role", "link");
      link.setAttribute("tabindex", "0");
    }
  }

  // A press is heard by the document, so that a copy of a drawing, as Claude's
  // expanded view shows one, is pressed as the drawing is.
  function listen() {
    const { links } = settings;
    const drawingOf = (link) => link.closest("svg[" + links.drawing + "]");
    const linkOf = (event) => event.composedPath().find((part) => part.localName === "a" && drawingOf(part));
    const open = (event, link) => {
      if (!link.hasAttribute(links.file)) return;
      event.preventDefault();
      reach(link.getRootNode().host, drawingOf(link).getAttribute(links.drawing), link.getAttribute(links.file), true)
        .catch(() => report("file unavailable"));
    };
    let down = null;
    document.addEventListener("pointerdown", (event) => {
      down = event.isTrusted ? { link: linkOf(event), x: event.clientX, y: event.clientY } : null;
    }, true);
    document.addEventListener("click", (event) => {
      if (!event.isTrusted) return;
      const from = down, link = linkOf(event);
      down = null;
      if (from && Math.hypot(event.clientX - from.x, event.clientY - from.y) > links.stillPx) return;
      if (link) return open(event, link);
      // A view that can be dragged takes the press to itself.
      const taken = from?.link;
      if (!taken?.isConnected || !event.target.contains(taken.getRootNode().host)) return;
      if (taken.hasAttribute("href")) taken.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, composed: true }));
      else open(event, taken);
    }, true);
    document.addEventListener("keydown", (event) => {
      const link = event.isTrusted && event.key === "Enter" && linkOf(event);
      if (link) open(event, link);
    }, true);
  }

  function identity(svg) {
    const words = (element) => [...element.querySelectorAll("tspan")]
      .filter((part) => !part.querySelector("tspan"))
      .map((part) => part.textContent).join("").replace(/\s/g, "");
    const labels = (selector, ignoreEmpty = false) => [...svg.querySelectorAll(selector)].map((element) =>
      [element.getAttribute("data-id") || element.querySelector("[data-id]")?.getAttribute("data-id") || "",
        words(element)]).filter(([, text]) => text || !ignoreEmpty).map((entry) => JSON.stringify(entry)).sort();
    const arrows = [...svg.querySelectorAll("path[data-id]")].map((path) => path.getAttribute("data-id")).sort();
    return JSON.stringify([labels("g.node"), labels("g.cluster-label"), labels("g.edgeLabel", true), arrows]);
  }

  async function draw(item) {
    const { host, old, mode } = item;
    if (!current(item)) return;
    const source = await sourceOf(host);
    if (!source) return report("source unavailable");
    if (!current(item)) return;
    const dress = (svg) => { try { marks.dress(svg, source); } catch { report("classes unavailable"); } };
    dress(old);
    if (!start.test(source) || excluded.some((pattern) => pattern.test(source))) return;
    if (old.querySelectorAll("g.node").length > settings.maxNodes ||
        old.querySelectorAll("path[data-id]").length > settings.config.maxEdges) return report("size");
    const result = await globalThis[settings.layoutBridge](source, mode);
    if (result?.kind !== "drawn") return report(result?.kind ?? "unavailable");
    if (!current(item) || source !== await sourceOf(host) || !current(item)) return;
    const next = drawing.decode(result.value);
    if (!next || identity(next) !== identity(old)) return report("drawing differs");
    await join(host, next, mode);
    if (!current(item)) return;
    next.setAttribute(settings.marker, settings.version);
    old.replaceWith(next);
    dress(next);
  }

  function wake(at = performance.now()) {
    if (running || scheduled <= at) return;
    clearTimeout(timer);
    scheduled = at;
    timer = setTimeout(drain, Math.max(0, at - performance.now()));
  }

  async function drain() {
    scheduled = Infinity;
    if (running || document.visibilityState !== "visible") return;
    const now = performance.now();
    let selected, rank = Infinity, next = Infinity;
    for (const host of visible) {
      const item = records.get(host)?.item;
      if (!item || item.attempted) continue;
      const r = range(host);
      if (!r) continue;
      if (item.after > now) { next = Math.min(next, item.after); continue; }
      const center = (Math.max(0, r.top) + Math.min(innerHeight, r.bottom)) / 2;
      const order = Math.abs(center - innerHeight * settings.priorityAnchor);
      if (order < rank) { selected = item; rank = order; }
    }
    // No FIFO of payloads: the only queued work is this next visible candidate.
    // Scrolling, edits or removal can change the choice before every dispatch.
    if (!selected) { if (next !== Infinity) wake(next); return; }
    selected.attempted = true;
    running = true;
    try { await draw(selected); } catch { report("unavailable"); }
    finally { running = false; wake(); }
  }

  const sync = (host) => {
    const record = records.get(host);
    if (!record || !visible.has(host)) return;
    if (host.shadowRoot && !record.shadow) {
      record.shadow = new MutationObserver(() => sync(host));
      record.shadow.observe(host.shadowRoot, { childList: true, subtree: true });
    }
    const old = chartOf(host), mode = modeOf(host);
    if (old === record.old && mode === record.mode) return;
    record.old = old;
    record.mode = mode;
    record.item = old && !old.hasAttribute(settings.marker) && Object.hasOwn(settings.modes, mode)
      ? { host, old, mode, after: performance.now() + settings.quietMs, attempted: false } : null;
    if (record.item) wake(record.item.after);
  };
  const resize = new ResizeObserver((entries) => entries.forEach(({ target }) => sync(target)));
  const outside = (host) => {
    const record = records.get(host);
    if (record) {
      record.shadow?.disconnect();
      record.shadow = record.old = record.mode = record.item = null;
    }
    visible.delete(host);
    resize.unobserve(host);
  };
  const intersection = new IntersectionObserver((entries) => {
    for (const { target, isIntersecting } of entries) {
      if (!target.isConnected || !records.has(target)) continue;
      if (!isIntersecting) outside(target);
      else {
        visible.add(target);
        resize.observe(target);
        sync(target);
      }
    }
  });
  function observe(host) {
    if (records.has(host) || !host.isConnected) return;
    records.set(host, {});
    intersection.observe(host);
  }
  function scan(node, use) {
    if (node.nodeType !== Node.ELEMENT_NODE) return;
    if (node.matches(settings.hostSelector)) use(node);
    node.querySelectorAll(settings.hostSelector).forEach(use);
  }
  new MutationObserver((edits) => {
    for (const edit of edits) {
      if (edit.type === "attributes") {
        if (edit.target.matches(settings.hostSelector)) {
          observe(edit.target);
          sync(edit.target);
        } else if (records.has(edit.target)) {
          outside(edit.target);
          intersection.unobserve(edit.target);
          records.delete(edit.target);
        }
        continue;
      }
      edit.removedNodes.forEach((node) => scan(node, (host) => {
        if (host.isConnected) return;
        outside(host);
        intersection.unobserve(host);
        records.delete(host);
      }));
      edit.addedNodes.forEach((node) => scan(node, observe));
    }
  }).observe(document, { childList: true, subtree: true, attributes: true, attributeFilter: [settings.modeAttribute] });
  document.addEventListener("visibilitychange", () => wake());
  listen();
  document.querySelectorAll(settings.hostSelector).forEach(observe);
  return true;
}
