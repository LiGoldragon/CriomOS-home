// Runs in the page world, where Claude's own React keeps the function its chat
// links open a file with. Asked about one file of one chart, it says whether that
// file can be opened from there, and opens it when it is pressed. Without a
// question it takes, from a page shown in the preview, the press of a link to a
// file, which Claude would else read as a web address. It opens nothing unpressed
// and nothing outside the folder the session works in.
(settings, ask) => {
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
  const scopeOf = (fiber) => {
    const { value } = propsOf(fiber);
    return value && typeof value === "object" && typeof value[links.opener] === "function" &&
      typeof value[links.resolver]?.toAbs === "function" ? value : null;
  };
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
  const clean = (file) => {
    const parts = [];
    for (const part of file.split("/")) {
      if (part === "..") parts.pop();
      else if (part && part !== ".") parts.push(part);
    }
    return "/" + parts.join("/");
  };

  // Where a file link of this element leads: the whole path, and what opens it.
  function place(element, file) {
    const line = above(fiberOf(element));
    if (!line.length || !new RegExp(links.path).test(file)) return null;
    const near = line.findIndex(scopeOf);
    const within = near < 0 ? line : line.slice(0, near);
    // A document open in a pane names its own file; a chat does not.
    const page = within.map((fiber) => propsOf(fiber).filePath ?? propsOf(fiber).file?.filePath)
      .find((name) => typeof name === "string");
    const top = line.at(-1);
    const scopes = near >= 0 ? [line[near]] : [...below(top.stateNode?.current ?? top)].filter(scopeOf);
    for (const fiber of scopes) {
      const scope = scopeOf(fiber);
      const whole = (name) => {
        const given = scope[links.resolver].toAbs(name);
        return typeof given === "string" && given.startsWith("/") ? clean(given) : null;
      };
      const probe = whole("x"), from = page === undefined ? probe : whole(page);
      if (!probe || !from) continue;
      const root = probe.slice(0, -1);
      let name = file;
      try { name = decodeURIComponent(file); } catch { /* as it is written */ }
      const target = clean(name.startsWith("/") ? name : from.slice(0, from.lastIndexOf("/") + 1) + name);
      if (!target.startsWith(root) || target === root) continue;
      // A pane may put its own function before that of the chat.
      const kind = [...below(fiber)].find((inner) => inner !== fiber && inner.type &&
        propsOf(inner).value === scope[links.opener])?.type;
      const own = kind && within.find((inner) => inner.type === kind && typeof propsOf(inner).value === "function");
      return { target, whole, open: own ? propsOf(own).value : scope[links.opener] };
    }
    return null;
  }

  function follow(element, file) {
    const found = place(element, file);
    if (!found) return false;
    const { target, whole, open } = found;
    // The app's own link to the same file, where the page has one.
    for (const link of document.querySelectorAll(links.appLink)) {
      const named = above(fiberOf(link)).slice(0, links.linkReach)
        .map((fiber) => propsOf(fiber).fileRef?.path).find((name) => typeof name === "string");
      if (named !== undefined && whole(named) === target) { link.click(); return true; }
    }
    open(target);
    return true;
  }

  if (ask) {
    const host = document.querySelector(settings.hostSelector + "[" + links.ticket + '="' + ask.ticket + '"]');
    if (!host) return false;
    return ask.open ? follow(host, ask.file) : place(host, ask.file) !== null;
  }

  function takes({ data }) {
    if (data?.channel !== "request" || typeof data.method !== "string" || !data.method.endsWith(links.request)) return false;
    const pressed = data.payload?.href, frame = document.activeElement;
    if (typeof pressed !== "string" || frame?.localName !== "iframe" || !navigator.userActivation.isActive) return false;
    const line = above(fiberOf(frame));
    const content = line.map((fiber) => propsOf(fiber).content).find((text) => typeof text === "string");
    if (content === undefined || !URL.canParse(frame.src) || new URL(frame.src).origin !== new URL(pressed).origin) return false;
    // The frame has read the link against its own address, where its "../" are
    // lost. The page's text still has it as it is written.
    const written = new Set([...new DOMParser().parseFromString(content, "text/html").querySelectorAll("a")]
      .map((link) => link.getAttribute("href") ?? link.getAttribute("xlink:href"))
      .filter((file) => file && new RegExp(links.path).test(file) && URL.parse(file, frame.src)?.href === pressed));
    const targets = new Set([...written].map((file) => place(frame, file)?.target));
    return targets.size === 1 && !targets.has(undefined) && follow(frame, [...written][0]);
  }
  const taken = (event) => { try { return takes(event); } catch { return false; } };
  window.addEventListener("message", (event) => { if (taken(event)) event.stopImmediatePropagation(); }, true);
  const port = Object.getOwnPropertyDescriptor(MessagePort.prototype, "onmessage");
  Object.defineProperty(MessagePort.prototype, "onmessage", { ...port, set(handler) {
    port.set.call(this, typeof handler !== "function" ? handler : function (event) {
      if (!taken(event)) return handler.call(this, event);
    });
  } });
}
