// Stands in for a page shown in Claude's preview: a press asks the app to open a
// link, over the port or over the window, as the preview does.
let port;
addEventListener("message", ({ ports }) => { port = ports[0]; });
addEventListener("click", ({ clientX }) => {
  const [way, href] = [
    ["port", location.origin + "/b/seven.md"], ["window", location.origin + "/b/seven.md"],
    ["port", "https://layout-probe.invalid/eight"], ["port", location.origin + "/b/nine.md"],
  ][Math.floor(4 * clientX / innerWidth)];
  const request = { channel: "request", method: "fixture.OpenExternal", requestId: String(performance.now()), payload: { href } };
  if (way === "port") port.postMessage(request);
  else parent.postMessage(request, "*");
});
