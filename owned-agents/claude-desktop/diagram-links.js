// Runs in the page world, where Claude's own React keeps the function its chat
// links open a file with. Asked about one file of one chart, it says whether that
// file can be opened from there, and opens it when it is pressed, in the chart or
// in the copy of it that Claude shows expanded. Without a
// question it takes, from a page shown in the preview, the press of a link to a
// file, which Claude would else read as a web address. It opens nothing unpressed
// and nothing outside the folder the session works in. Where it steps aside it
// says why: a press in the preview to `tell`, a question in its answer.
(settings, ask, tell) => {
  const { links } = settings;
  const fiberOf = (element) => {
    const key = Object.keys(element).find((name) => name.startsWith(settings.fiberPrefix));
    return key && element[key];
  };
  const above = (fiber) => {
    const line = [];
    for (; fiber && line.length < links.reach; fiber = fiber.return) line.push(fiber);
    return line;
  };
  const propsOf = (fiber) => fiber.memoizedProps ?? {};
  const given = (fiber) => {
    const { value } = propsOf(fiber);
    return value && typeof value === "object" ? value : {};
  };
  const opens = (fiber) => typeof given(fiber)[links.opener] === "function";
  const absolute = (file) => file.startsWith("/");
  // Depth first, in the order of the page.
  function* below(top) {
    const open = [top];
    for (let seen = 0; open.length && seen < links.search; seen++) {
      const fiber = open.pop();
      yield fiber;
      if (fiber.sibling && fiber !== top) open.push(fiber.sibling);
      if (fiber.child) open.push(fiber.child);
    }
  }
  // Without ".", ".." and doubled "/"; null where ".." leaves the top.
  const tidy = (file) => {
    const parts = [];
    for (const part of file.split("/")) {
      if (part === "..") { if (parts.pop() === undefined) return null; }
      else if (part && part !== ".") parts.push(part);
    }
    return parts.join("/");
  };

  // The name of a file from the session's folder, and null outside it. A session
  // the app runs itself gives its folder. One that is only shown in the app, as
  // one of remote control, gives no folder, but still shortens a path within it.
  function namer(fiber) {
    for (const value of above(fiber).map(given)) {
      const toAbs = value[links.resolver]?.toAbs, shorten = value[links.shortener];
      if (typeof toAbs === "function") {
        const probe = toAbs("x");
        if (typeof probe !== "string" || !probe.endsWith("/x")) continue;
        const root = probe.slice(0, -1);
        return { root, by: links.resolver, within(file) {
          const whole = toAbs(file), name = typeof whole === "string" && absolute(whole) ? tidy(whole) : null;
          return name !== null && ("/" + name).startsWith(root) ? ("/" + name).slice(root.length) || null : null;
        } };
      }
      if (typeof shorten === "function") return { by: links.shortener, within(file) {
        if (file.startsWith("~")) return null;
        const name = tidy(file);
        if (!absolute(file)) return name || null;
        const short = name === null ? null : shorten("/" + name);
        return typeof short === "string" && short && !absolute(short) && !short.startsWith("~") ? tidy(short) : null;
      } };
    }
    return null;
  }

  // Where a file link of this element leads, and what opens it; or why nowhere.
  function place(element, file) {
    const line = above(fiberOf(element));
    if (!line.length) return { why: "the chart or page has no place in Claude's tree" };
    if (!new RegExp(links.path).test(file)) return { why: "not a path" };
    const near = line.findIndex(opens);
    const within = near < 0 ? line : line.slice(0, near);
    // A document open in a pane names its own file; a chat does not.
    const page = within.map((fiber) => propsOf(fiber).filePath ?? propsOf(fiber).file?.filePath)
      .find((name) => typeof name === "string");
    const top = line.at(-1);
    const scopes = near >= 0 ? [line[near]] : [...below(top.stateNode?.current ?? top)].filter(opens);
    if (!scopes.length) return { why: "no " + links.opener };
    let why;
    for (const fiber of scopes) {
      const names = namer(fiber);
      if (!names) { why = "no " + links.resolver + ", no " + links.shortener; continue; }
      const from = page === undefined ? "" : names.within(page);
      if (from === null) { why = "its page is outside the folder: " + page; continue; }
      let name = file;
      try { name = decodeURIComponent(file); } catch { /* as it is written */ }
      const sought = absolute(name) ? name : tidy(from.slice(0, from.lastIndexOf("/") + 1) + name);
      const target = sought && names.within(sought);
      if (!target) { why = "outside the folder, from " + (page ?? "the chat"); continue; }
      // The path in the form the page has it, since that is what it can open.
      const root = names.root ?? (absolute(name) ? sought.slice(0, sought.lastIndexOf(target))
        : page?.endsWith(from) ? page.slice(0, page.length - from.length) : "");
      // A pane may put its own function before that of the chat.
      const kind = [...below(fiber)].find((inner) => inner !== fiber && inner.type &&
        propsOf(inner).value === given(fiber)[links.opener])?.type;
      const own = kind && within.find((inner) => inner.type === kind && typeof propsOf(inner).value === "function");
      return { target, whole: root + target, names, by: names.by, open: own ? propsOf(own).value : given(fiber)[links.opener] };
    }
    return { why };
  }

  function follow(element, found) {
    // The app's own link to the same file, where the page has one.
    for (const link of element.ownerDocument.querySelectorAll(links.appLink)) {
      const named = above(fiberOf(link)).slice(0, links.linkReach)
        .map((fiber) => propsOf(fiber).fileRef?.path).find((name) => typeof name === "string");
      if (named !== undefined && found.names.within(named) === found.target) { link.click(); return "by the app's link"; }
    }
    found.open(found.whole);
    return "by " + links.opener;
  }

  // The chats popped out to windows of their own are drawn by the first window's
  // script, and their frames speak to it. So every window adds its document here,
  // and the files its drawings can open.
  let first = window;
  try { while (first.opener && first.opener.origin === window.origin) first = first.opener; } catch { /* the last one */ }
  if (!Object.hasOwn(first, links.shared)) Object.defineProperty(first, links.shared, { value: { documents: new Set(), kept: new Map() } });
  const { documents, kept } = first[links.shared];

  // The expanded view may stand elsewhere in Claude's tree than its chart, and
  // outlast it. So a file is found from the chart, and what was found is kept.
  if (ask) {
    const host = document.querySelector("[" + links.ticket + '="' + ask.ticket + '"]');
    const key = ask.drawing + " " + ask.file, before = ask.open ? kept.get(key) : undefined;
    const chart = ask.open ? before?.chart.deref() : host;
    const found = !host || (ask.open && !before) ? { why: "the chart is gone" } : chart?.isConnected ? place(chart, ask.file) : before.found;
    if (found.why) return { opens: false, said: (ask.open ? "not opened: " : "left plain: ") + found.why };
    if (!ask.open) {
      kept.set(key, { chart: new WeakRef(host), found });
      if (kept.size > links.kept) kept.delete(kept.keys().next().value);
      return { opens: true, said: "can open " + found.whole + ", folder by " + found.by };
    }
    const how = follow(host, found);
    if (host.matches(settings.hostSelector)) return { opens: true, said: "opened " + found.whole + " " + how };
    // What opens stands behind a view in a dialog, which closes as by its key. The
    // key goes to nothing else: in a chat it would stop the work that is running.
    const dialog = host.closest(links.dialog);
    dialog?.dispatchEvent(new KeyboardEvent("keydown", { key: links.closeKey, code: links.closeKey, bubbles: true, cancelable: true }));
    return { opens: true, said: "opened " + found.whole + " " + how + ", from the expanded view" + (dialog ? "" : ", beside the chat") };
  }
  documents.add(document);

  // The frames just pressed in, and of them the one that asks: a window's message
  // names its source, and a port's has the frame's name before its id.
  function pressedFrames({ data, source }) {
    const frames = [];
    for (const page of documents) {
      const view = page.defaultView;
      if (!view || view.closed) { documents.delete(page); continue; }
      if (page.activeElement?.localName === "iframe" && view.navigator.userActivation.isActive) frames.push(page.activeElement);
    }
    if (source) return frames.filter((frame) => frame.contentWindow === source);
    const key = new RegExp(links.frameKey);
    const asking = frames.filter(({ name }) => key.test(name) && String(data.requestId).startsWith(name));
    return asking.length ? asking : frames;
  }
  function takes(event) {
    const { data } = event;
    if (data?.channel !== "request" || typeof data.method !== "string" || !data.method.endsWith(links.request)) return false;
    const pressed = data.payload?.href;
    const aside = (why) => { tell("preview: " + String(pressed) + " left to Claude: " + why); return false; };
    if (typeof pressed !== "string") return aside("not an address");
    const frames = pressedFrames(event);
    if (frames.length !== 1) return aside(frames.length + " pressed frames in " + documents.size + " windows");
    const [frame] = frames, line = above(fiberOf(frame));
    if (!URL.canParse(frame.src) || new URL(frame.src).origin !== new URL(pressed).origin) return aside("an address of its own");
    const content = line.map((fiber) => propsOf(fiber).content).find((text) => typeof text === "string");
    if (content === undefined) return aside("the page's text was not found");
    // The frame has read the link against its own address, where its "../" are
    // lost. The page's text still has it as it is written.
    const written = [...new Set([...new DOMParser().parseFromString(content, "text/html").querySelectorAll("a")]
      .map((link) => link.getAttribute("href") ?? link.getAttribute("xlink:href"))
      .filter((file) => file && new RegExp(links.path).test(file) && URL.parse(file, frame.src)?.href === pressed))];
    if (!written.length) return aside("the page names no such file");
    const places = written.map((file) => place(frame, file)), astray = places.find((found) => found.why);
    if (astray) return aside(astray.why);
    if (new Set(places.map((found) => found.target)).size !== 1) return aside("it may be one of several files: " + written.join(", "));
    tell("preview: opened " + places[0].whole + " " + follow(frame, places[0]) + ", folder by " + places[0].by);
    return true;
  }
  const taken = (event) => {
    try { return takes(event); } catch (error) {
      try { tell("preview: failed: " + String(error?.message ?? error)); } catch { /* it is Claude's */ }
      return false;
    }
  };
  window.addEventListener("message", (event) => { if (taken(event)) event.stopImmediatePropagation(); }, true);
  const port = Object.getOwnPropertyDescriptor(MessagePort.prototype, "onmessage");
  Object.defineProperty(MessagePort.prototype, "onmessage", { ...port, set(handler) {
    port.set.call(this, typeof handler !== "function" ? handler : function (event) {
      if (!taken(event)) return handler.call(this, event);
    });
  } });
  tell("listens, in " + (first === window ? "the first window" : "a window of its own"));
}
