(function installDetachedTitle(settings, WindowManager) {
  "use strict";

  const usable = (title) => typeof title === "string" &&
    Boolean(title.trim()) && !settings.placeholderTitles.includes(title.trim());

  function waitForTitle(win) {
    const contents = win.webContents;
    const methods = new Map();
    let requestedShow, title, timer;
    let expired = false;

    function wrap(name, invoke) {
      methods.set(name, Object.getOwnPropertyDescriptor(win, name));
      const original = win[name].bind(win);
      Object.defineProperty(win, name, {
        configurable: true, writable: true,
        value: (...args) => invoke(original, args),
      });
    }

    function stopWaiting() {
      clearTimeout(timer);
      win.off("page-title-updated", onPageTitle);
      win.off("close", cancelShow);
      win.off("closed", stopWaiting);
      for (const [name, property] of methods) {
        if (property) Object.defineProperty(win, name, property);
        else delete win[name];
      }
    }

    function cancelShow() {
      requestedShow = undefined;
    }

    function reveal() {
      if (!requestedShow || win.isDestroyed()) return;
      const titled = usable(title) && win.getTitle() === title;
      if (!titled && !expired) return;
      const show = requestedShow;
      cancelShow();
      stopWaiting();
      if (!titled) win.setTitle(settings.fallbackTitle);
      show();
    }

    function requestShow(show, args) {
      requestedShow = () => show(...args);
      reveal();
      if (requestedShow && timer === undefined) {
        timer = setTimeout(() => {
          expired = true;
          reveal();
        }, settings.waitMs);
      }
    }

    function onPageTitle(event, value, explicit) {
      const frame = contents.mainFrame;
      if (!event.defaultPrevented && explicit && usable(value) &&
          frame?.origin === settings.origin && (!frame.url || frame.url === settings.detachedUrl)) {
        // Electron's default title handling comes after the event. Apply it
        // ourselves so that it is already on the native window at reveal.
        win.setTitle(value);
      }
    }

    wrap("setTitle", (setTitle, [value]) => {
      setTitle(value);
      title = value;
      // An UpdateWindow can set both title and visibility in one vendor call.
      // Let a hide in that same call cancel the pending show.
      if (requestedShow) queueMicrotask(reveal);
    });
    wrap("show", requestShow);
    wrap("showInactive", requestShow);
    wrap("hide", (hide, args) => {
      cancelShow();
      return hide(...args);
    });
    win.on("page-title-updated", onPageTitle);
    win.on("close", cancelShow);
    win.once("closed", stopWaiting);
  }

  const setup = WindowManager.prototype.setupForWebContents;
  WindowManager.prototype.setupForWebContents = function (owner, ...args) {
    // Vendor main-view hooks are already installed. Run before the vendor
    // manager consumes the registration and requests its initial show.
    owner.on("did-create-window", (win, { frameName, url }) => {
      if (win.isDestroyed() || url !== settings.detachedUrl ||
          !frameName.startsWith(settings.framePrefix)) return;
      const pending = this.pendingWindows.get(frameName);
      if (pending?.ownerWebContentsId !== owner.id || usable(pending.props.title)) return;
      const contents = win.webContents;
      const opener = contents.opener;
      if (!opener || opener !== owner.mainFrame || opener.origin !== settings.origin ||
          contents.mainFrame.origin !== settings.origin) return;
      waitForTitle(win);
    });
    return setup.call(this, owner, ...args);
  };
})
