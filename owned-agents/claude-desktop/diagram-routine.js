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

  // Mermaid's spring layout can stop with two faces on top of each
  // other. Keep its tree, its root and the offsets inside each branch.
  function separate(svg, spec, bounds) {
    const nodes = new Map(), edges = [];
    const nodeId = new RegExp(spec.nodeId), edgeId = new RegExp(spec.edgeId);
    for (const group of svg.querySelectorAll(spec.node)) {
      const key = nodeId.exec(group.id)?.[1];
      const face = group.querySelector(spec.face);
      if (!key || !face) return;
      const box = bounds(group);
      nodes.set(key, { group, box, face: bounds(face), round: face.matches(spec.round),
        children: [], dx: 0, dy: 0 });
    }
    for (const line of svg.querySelectorAll(spec.edge)) {
      const match = edgeId.exec(line.getAttribute(spec.name));
      const from = nodes.get(match?.[1]), to = nodes.get(match?.[2]);
      if (!from || !to) return;
      from.children.push(to);
      to.parent = from;
      edges.push({ from, to, line });
    }
    const tree = [...nodes.values()];
    const gap = spec.gap - spec.epsilon;
    const apart = (a, b) => a.right + gap <= b.left || b.right + gap <= a.left ||
      a.bottom + gap <= b.top || b.bottom + gap <= a.top;
    if (tree.every((a, i) => tree.slice(0, i).every((b) => apart(a.box, b.box)))) return;

    const offset = (box, x, y) => ({ left: box.left + x, right: box.right + x,
      top: box.top + y, bottom: box.bottom + y });
    const move = (node, x, y) => {
      node.dx += x;
      node.dy += y;
      node.box = offset(node.box, x, y);
      node.face = offset(node.face, x, y);
    };
    const middle = ({ left, right, top, bottom }) => ({ x: (left + right) / 2, y: (top + bottom) / 2 });
    // The straight line from one centre to the other, ending at each rim.
    const rim = ({ face, round }, other) => {
      const a = middle(face), b = middle(other.face);
      const x = b.x - a.x, y = b.y - a.y;
      const w = (face.right - face.left) / 2, h = (face.bottom - face.top) / 2;
      const length = round ? Math.hypot(x / w, y / h) : Math.max(Math.abs(x / w), Math.abs(y / h));
      return { x: a.x + x / length, y: a.y + y / length };
    };
    // Clip the segment's parameter interval to the two strips of the label.
    function crosses(a, b, box) {
      let low = 0, high = 1;
      for (const [start, end, min, max] of [[a.x, b.x, box.left, box.right], [a.y, b.y, box.top, box.bottom]]) {
        if (start === end) {
          if (start < min || start > max) return false;
        } else {
          const p = (min - start) / (end - start), q = (max - start) / (end - start);
          low = Math.max(low, Math.min(p, q));
          high = Math.min(high, Math.max(p, q));
        }
      }
      return low < high;
    }
    for (const node of tree) node.words = [...node.group.querySelectorAll(spec.words)].map(bounds);
    // Only lines crossing the boundary of the moving branch can change
    // their relation to its words, or to the words outside it.
    function cuts(branch, x, y) {
      let count = 0;
      for (const { from, to } of edges) {
        const a = middle(from.face), b = middle(to.face);
        if (branch.has(from)) { a.x += x; a.y += y; }
        if (branch.has(to)) { b.x += x; b.y += y; }
        for (const node of tree) {
          if (node === from || node === to) continue;
          const dx = branch.has(node) ? x : 0, dy = branch.has(node) ? y : 0;
          if (node.words.some((box) => crosses(a, b, offset(box, node.dx + dx, node.dy + dy)))) count++;
        }
      }
      return count;
    }

    // Parents precede their children. Once placed, a box stays put.
    const root = tree.find((node) => !node.parent);
    const placed = [], pending = new Set(), priority = new Map();
    const room = ({ box: a }) => {
      const b = root.box;
      return Math.max(a.left - b.right, b.left - a.right, a.top - b.bottom, b.top - a.bottom);
    };
    function place(node) {
      if (placed.some((other) => !apart(node.box, other.box))) {
        const branch = new Set([node]);
        for (const part of branch) for (const child of part.children) branch.add(child);
        // Each fixed box forbids a rectangle of translations. The nearest
        // free point lies on a side, or where two such sides meet.
        const a = node.box, xs = new Set([0]), ys = new Set([0]);
        for (const { box: b } of placed) {
          xs.add(b.left - a.right - spec.gap).add(b.right - a.left + spec.gap);
          ys.add(b.top - a.bottom - spec.gap).add(b.bottom - a.top + spec.gap);
        }
        const near = (values) => [...values].sort((u, v) => Math.abs(u) - Math.abs(v));
        const rows = near(ys);
        const outside = tree.filter((part) => !branch.has(part));
        const before = cuts(branch, 0, 0);
        let limit = Infinity, best;
        for (const x of near(xs)) {
          if (Math.abs(x) > limit) break;
          for (const y of rows) {
            const distance = Math.hypot(x, y);
            if (distance > limit) break;
            const box = offset(a, x, y);
            if (placed.some((other) => !apart(box, other.box))) continue;
            limit = Math.min(limit, distance + spec.detour);
            const hits = Math.max(0, cuts(branch, x, y) - before);
            let clashes = 0;
            for (const part of branch) {
              const shifted = offset(part.box, x, y);
              for (const other of outside) if (!apart(shifted, other.box) && apart(part.box, other.box)) clashes++;
            }
            if (!best || hits < best.hits || (hits === best.hits && (clashes < best.clashes ||
              (clashes === best.clashes && distance < best.distance)))) best = { x, y, distance, hits, clashes };
          }
        }
        for (const part of branch) move(part, best.x, best.y);
      }
      placed.push(node);
      for (const child of node.children) pending.add(child);
    }
    // In a crowded fork, a leaf may have to go a long way because a
    // neighbour has already taken the only gap. Give the most displaced
    // branches first choice on another pass, always from the native drawing.
    const native = tree.map((node) => ({ ...node }));
    const before = cuts(new Set(), 0, 0);
    let best;
    for (let pass = 0; pass < spec.rounds; pass++) {
      placed.length = 0;
      tree.forEach((node, i) => Object.assign(node, native[i]));
      pending.add(root);
      while (pending.size) {
        const first = [...pending].sort((a, b) => priority.get(b) - priority.get(a) ||
          (pass ? room(a) - room(b) : 0))[0];
        pending.delete(first);
        place(first);
      }
      const distance = Math.hypot(...tree.flatMap(({ dx, dy }) => [dx, dy]));
      const extra = Math.max(0, cuts(new Set(), 0, 0) - before);
      const cost = distance + spec.penalty * extra;
      if (!best || cost < best.cost) best = { cost, layout: tree.map((node) => ({ ...node })) };
      if (!extra && distance <= spec.detour) break;
      priority.clear();
      for (const node of tree) for (let p = node; p; p = p.parent) {
        priority.set(p, Math.max(priority.get(p) || 0, Math.hypot(node.dx, node.dy)));
      }
    }
    tree.forEach((node, i) => Object.assign(node, best.layout[i]));

    for (const { group, dx, dy } of tree) if (dx || dy) {
      group.setAttribute("transform", "translate(" + dx + "," + dy + ") " + group.getAttribute("transform"));
    }
    for (const { line, from, to } of edges) {
      if (from.dx === to.dx && from.dy === to.dy) {
        if (from.dx || from.dy) line.setAttribute("transform", "translate(" + from.dx + "," + from.dy + ")");
      } else {
        const a = rim(from, to), b = rim(to, from);
        line.setAttribute("d", "M" + a.x + "," + a.y + "L" + b.x + "," + b.y);
        line.setAttribute(spec.points, btoa(JSON.stringify([a, b])));
      }
    }
    const box = svg.getBBox(), view = svg.viewBox.baseVal;
    view.x = box.x - spec.margin;
    view.y = box.y - spec.margin;
    view.width = box.width + 2 * spec.margin;
    view.height = box.height + 2 * spec.margin;
    svg.style.maxWidth = view.width + "px";
  }

  // Measure in the drawing's units, not in chat pixels. The same viewBox
  // must work in the chat and when the drawing is opened at full size.
  function nativeLayout(svg) {
    const kind = svg.getAttribute("aria-roledescription");
    const spec = Object.hasOwn(settings.nativeLayout, kind) && settings.nativeLayout[kind];
    if (!spec) return;
    const view = svg.viewBox.baseVal;
    const back = svg.getScreenCTM().inverse();
    const bounds = (item) => {
      const box = item.getBoundingClientRect();
      const a = new DOMPoint(box.left, box.top).matrixTransform(back);
      const b = new DOMPoint(box.right, box.bottom).matrixTransform(back);
      return { left: a.x, right: b.x, top: a.y, bottom: b.y };
    };
    if (kind === "mindmap") return separate(svg, spec, bounds);
    const changes = [];
    if (kind === "sequence") {
      const words = [...svg.querySelectorAll(spec.words)].filter((t) => t.textContent.trim()).map(bounds);
      // Keep the dash pattern and the line's identity. The label may be
      // transparent, so remove the ink instead of painting over it.
      for (const line of svg.querySelectorAll(spec.line)) {
        const x = line.x1.baseVal.value, end = line.y2.baseVal.value;
        let cursor = line.y1.baseVal.value;
        const runs = [];
        for (const box of words.filter((b) => b.left - spec.gap < x && x < b.right + spec.gap)
          .sort((a, b) => a.top - b.top)) {
          if (box.bottom <= cursor || box.top >= end) continue;
          if (box.top - spec.gap > cursor) runs.push([cursor, box.top - spec.gap]);
          cursor = Math.max(cursor, box.bottom + spec.gap);
        }
        if (cursor < end) runs.push([cursor, end]);
        if (runs.length === 1 && runs[0][0] === line.y1.baseVal.value && runs[0][1] === end) continue;
        const pieces = runs.map(([a, b], index) => {
          const piece = line.cloneNode(false);
          if (index) piece.removeAttribute("id");
          piece.setAttribute("y1", a);
          piece.setAttribute("y2", b);
          return piece;
        });
        changes.push(() => line.replaceWith(...pieces));
      }
      const foot = Math.max(...words.map((b) => b.bottom)) + spec.foot;
      if (foot > view.y + view.height) changes.push(() => { view.height = foot - view.y; });
    } else if (kind === "kanban") {
      // Each card stays centred under its column. Give the column the
      // greatest extra width any card needs, carrying later columns along.
      const columns = [...svg.querySelectorAll(spec.column)].map((group) => {
        const face = group.querySelector(spec.face);
        return { group, face, box: bounds(face), cards: [], extra: 0 };
      });
      for (const card of svg.querySelectorAll(spec.card)) {
        const face = card.querySelector(spec.face), box = bounds(face);
        const center = (box.left + box.right) / 2;
        const column = columns.find((c) => c.box.left < center && center < c.box.right);
        if (!column) return;
        const extra = Math.max(0, ...[...card.querySelectorAll("text")].filter((t) => t.textContent.trim())
          .map((t) => bounds(t).right + spec.inset - box.right));
        column.cards.push({ card, face });
        column.extra = Math.max(column.extra, extra);
      }
      let shift = 0;
      const move = (item, dx) => {
        const transform = item.getAttribute("transform") ?? "";
        changes.push(() => item.setAttribute("transform", "translate(" + dx + ",0) " + transform));
      };
      for (const { group, face, cards, extra } of columns) {
        if (shift) move(group, shift);
        if (extra) {
          changes.push(() => { face.width.baseVal.value += extra; });
          move(group.querySelector(".cluster-label"), extra / 2);
        }
        for (const { card, face } of cards) {
          if (shift || extra) move(card, shift + extra / 2);
          if (extra) {
            changes.push(() => { face.x.baseVal.value -= extra / 2; face.width.baseVal.value += extra; });
            for (const label of card.querySelectorAll(":scope > g.label")) {
              move(label, Math.sign(label.transform.baseVal.getItem(0).matrix.e) * extra / 2);
            }
          }
        }
        shift += extra;
      }
      if (shift) changes.push(() => {
        view.width += shift;
        svg.style.maxWidth = view.width + "px";
      });
    }
    for (const apply of changes) apply();
  }

  const stateSource = new RegExp(settings.stateSource);
  function identity(svg, state) {
    if (state) {
      // State ids contain renderer counters. Compare the words by part instead.
      const labels = [...svg.querySelectorAll("text")].map((part) =>
        part.textContent.replace(/\s/g, "")).filter(Boolean).sort();
      return JSON.stringify([labels, svg.querySelectorAll("g.node").length,
        svg.querySelectorAll("path.transition").length]);
    }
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
    nativeLayout(old);
    if (!start.test(source) || excluded.some((pattern) => pattern.test(source))) return;
    if (old.querySelectorAll("g.node").length > settings.maxNodes ||
        old.querySelectorAll("path[data-id]").length > settings.config.maxEdges) return report("size");
    const result = await globalThis[settings.layoutBridge](source, mode);
    if (result?.kind !== "drawn") return report(result?.kind ?? "unavailable");
    if (!current(item) || source !== await sourceOf(host) || !current(item)) return;
    const next = drawing.decode(result.value);
    const state = stateSource.test(source);
    if (!next || identity(next, state) !== identity(old, state)) return report("drawing differs");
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
