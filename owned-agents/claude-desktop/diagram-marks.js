// A chart gives a box or a line its class by name; here the parts that it is
// drawn with are found in the finished drawing and told apart, so that the one
// stylesheet reaches them. Where each kind of diagram has its parts stands in
// the settings. Nothing is moved, and a kind not named there stays as it is.
(settings) => {
  const spec = settings.marks;
  const statement = new RegExp(spec.statement, "gm"), target = new RegExp(spec.target, "g");
  const inline = new RegExp(spec.inline, "gm"), className = new RegExp(settings.looks.className);
  const plain = (words) => words.replace(/\s/g, "");
  const mark = (part) => spec.attribute + part;
  const clear = (color) => !color || color === "none" || color === "transparent" || /^rgba\(.*,\s*0\)$/.test(color);
  // The paint Mermaid gave, whatever a look has made of it since.
  const paint = (element) => {
    const probe = new Option().style;
    probe.color = element?.style.fill || element?.getAttribute("fill") || "";
    return probe.color;
  };

  // What the chart says: [{ name | number, classes }], in its order.
  function sayings(source, kind) {
    const said = [];
    const add = (name, classes) => {
      const number = new RegExp(spec.number).exec(name);
      const names = classes.split(/[\s,]+/).filter((one) => className.test(one));
      if (names.length) said.push(number ? { number: Number(number[1]), names } : { name: plain(name), names });
    };
    for (const [, targets, classes] of source.matchAll(statement)) {
      for (const [, quoted, bare] of targets.matchAll(target)) add(quoted ?? bare, classes);
    }
    if (spec.inlineKinds.includes(kind)) for (const [, name, classes] of source.matchAll(inline)) add(name, classes);
    return said;
  }

  function dress(svg, source) {
    const role = svg.getAttribute("aria-roledescription");
    const kind = Object.hasOwn(spec.kinds, role ?? "") && spec.kinds[role];
    if (!kind) return 0;
    const said = sayings(source, role);
    if (!said.length) return 0;
    const all = (root, selector) => [...root.querySelectorAll(selector)];
    const ownId = (element) => {
      const id = element.getAttribute("id") ?? "";
      return id.startsWith(svg.id + "-") ? id.slice(svg.id.length + 1) : id;
    };
    const add = (element, part, names) => {
      const had = (element.getAttribute(mark(part)) ?? "").split(" ").filter(Boolean);
      element.setAttribute(mark(part), [...new Set([...had, ...names])].join(" "));
    };

    // Where a part stands, as seen from the element its item is found by.
    const places = {
      self: (item) => [item.element],
      in: (item, place) => all(item.element, place.in),
      beside: (item, place) => all(item.element.parentNode, place.beside),
      // Up to where the next item of its own begins.
      after: (item, place) => {
        const found = [];
        for (let next = item.element.nextElementSibling; next && !item.peers.has(next); next = next.nextElementSibling) {
          if (next.matches(place.after)) found.push(next);
          found.push(...all(next, place.after));
        }
        return found;
      },
      // The one of the same place in its row.
      same: (item, place) => all(svg, place.same).slice(item.place, item.place + 1),
      named: (item, place) => all(svg, place.named).filter((one) => ownId(one) === ownId(item.element) + place.ending),
      sharing: (item, place) => all(svg, place.sharing)
        .filter((one) => one.getAttribute(place.attribute) === item.element.getAttribute(place.attribute)),
      // Those that Mermaid has numbered as it has this one.
      kin: (item, place) => {
        const number = new RegExp(place.take).exec(item.element.getAttribute("class"))?.[1];
        return number === undefined ? [] : all(svg, place.kin).filter((one) => one.classList.contains(place.stem + number));
      },
      // What Mermaid has painted as this item alone.
      painted: (item, place) => {
        const own = paint(item.element.querySelector(place.by));
        if (!own || [...item.peers].filter((peer) => paint(peer.querySelector(place.by)) === own).length !== 1) return [];
        const probe = new Option().style;
        return all(svg, place.painted).filter((one) => {
          probe.color = one.getAttribute(place.attribute) ?? "";
          return probe.color === own;
        });
      },
      alike: (item, place) => {
        const own = paint(item.element);
        const found = all(svg, place.alike).filter((one) => own && paint(one.querySelector(place.by)) === own);
        return found.length === 1 ? all(found[0], place.take) : [];
      },
    };
    const find = (item, list) => list.flatMap((place) => {
      const found = places[Object.keys(place).find((key) => Object.hasOwn(places, key))](item, place);
      return place.first ? found.slice(0, 1) : found;
    });

    // The end of a line is shared by all lines: a line of its own colour gets its own.
    function ends(line, names) {
      const width = parseFloat(getComputedStyle(line).strokeWidth);
      if (width < spec.leastWidth) line.setAttribute(mark("least"), "");
      for (const attribute of spec.ends) {
        const id = /#([^"')]+)["']?\)$/.exec(line.getAttribute(attribute) ?? "")?.[1];
        const shared = id && all(svg, "marker").find((marker) => marker.id === id);
        if (!shared) continue;
        const own = shared.cloneNode(true);
        for (const element of all(own, "*")) element.removeAttribute("id");
        own.id = [id, ...names].join("-");
        if (!all(svg, "marker").some((marker) => marker.id === own.id)) {
          // Some ends grow with their line: this one keeps its size.
          if ((own.getAttribute("markerUnits") ?? "strokeWidth") === "strokeWidth") {
            const size = ["markerWidth", "markerHeight"].map((name) => parseFloat(own.getAttribute(name) ?? "3"));
            if (!own.hasAttribute("viewBox")) own.setAttribute("viewBox", "0 0 " + size.join(" "));
            own.setAttribute("markerUnits", "userSpaceOnUse");
            own.setAttribute("markerWidth", size[0] * width);
            own.setAttribute("markerHeight", size[1] * width);
          }
          shared.after(own);
          const drawn = all(shared, spec.endShapes);
          for (const [index, element] of all(own, spec.endShapes).entries()) {
            // Its paint may hang on the name it had.
            const { fill, stroke, strokeWidth } = getComputedStyle(drawn[index]);
            Object.assign(element.style, { fill, stroke, strokeWidth });
            if (!clear(stroke)) add(element, "rim", names);
            // A hollow end stays hollow.
            if (!clear(fill) && (clear(stroke) || fill === stroke)) add(element, "head", names);
          }
        }
        line.setAttribute(attribute, "url(#" + own.id + ")");
      }
    }

    // Words that stand on the page itself get a ground to stand on.
    function plate(words, names) {
      const box = words.getBBox(), ground = document.createElementNS(svg.namespaceURI, "rect");
      const [x, y] = spec.platePadding;
      for (const [name, value] of Object.entries({ x: box.x - x, y: box.y - y,
        width: box.width + 2 * x, height: box.height + 2 * y })) ground.setAttribute(name, value);
      if (words.hasAttribute("transform")) ground.setAttribute("transform", words.getAttribute("transform"));
      words.before(ground);
      add(ground, "shape", names);
      add(words, "words", names);
    }

    let dressed = 0, lines = 0;
    for (const form of kind.map((name) => spec.items[name])) {
      const found = all(svg, form.each), rows = new Map();
      const items = found.map((element) => {
        const place = rows.get(element.parentNode) ?? 0;
        rows.set(element.parentNode, place + 1);
        return { element, place, peers: new Set(found) };
      });
      for (const item of items) {
        const number = form.numbered ? ++lines : 0;
        const names = new Set();
        for (const { from, take } of form.names ?? []) {
          const value = from === "id" ? ownId(item.element) : item.element.getAttribute(from) ?? "";
          const name = new RegExp(take).exec(value)?.[1];
          if (name) names.add(plain(name));
        }
        for (const words of find(item, form.label ?? [])) {
          const text = new RegExp(form.labelTake ?? "^([^]*)$").exec(words.textContent)?.[1];
          if (text?.trim()) names.add(plain(text));
        }
        const own = said.filter((one) => one.name === undefined ? one.number === number : names.has(one.name))
          .flatMap((one) => one.names);
        if (!own.length) continue;
        dressed++;
        for (const [part, where] of Object.entries(form.parts)) {
          for (const element of find(item, where)) {
            if (part === "plate") plate(element, own);
            else {
              add(element, part, own);
              if (part === "line") ends(element, own);
            }
          }
        }
      }
    }
    return dressed;
  }
  return { dress };
}
