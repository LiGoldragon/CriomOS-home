# Flowcharts in Claude Desktop

Claude draws first. Once a plain Mermaid flowchart is visible and has stopped
changing, CriomOS can replace it with ELK. The native drawing stays visible
until the replacement has passed its checks. A layout can look different or
push the text below it down. Scroll position affects which chart is drawn
next: the nearest visible card to the middle of the window goes first.

One layout runs at a time in an unattached, sandboxed
[Electron WebContentsView](https://www.electronjs.org/docs/latest/api/web-contents-view)
in an offline session. Its renderer must be distinct from the app's. On a
deadline the broker closes that view without waiting for the renderer's
unload; a later chart gets a new renderer. The view is also closed when idle.
Each window can have one outstanding request. A drawing's completion hands
off to the next waiting window; no window retries on a timer. DOM and shadow
tree changes, visibility, intersection and resize drive chart selection; the
quiet period and time limits are one-shot timers.
No chart markup or stylesheet is passed back to chat. Only a checked tree of
plain SVG shapes and text is reconstructed, with local references and a
restricted set of paint and typography properties. Effects such as filters
are not copied.

No word is cut. A label turns at its spaces, and its box grows to its longest
word, in every kind of diagram that Mermaid wraps this way: in Claude's own
drawing and in ours. The [word rule](diagram-words.js) runs in the page's script
world and in the engine's. `words.cut` in the settings names what may still be
cut: text in scripts written without spaces. If Claude's Mermaid comes to wrap
another way, its words are cut as before and nothing else changes.

What stands in angle brackets is drawn: `Option<Node>`, a name that is also an
HTML tag as in `Option<Title>`, or one inside another. `words.tags` names the
tags that go on working as tags, `<br>` among them. The rule acts in the page
only while Claude draws a chart, which `words.whileDrawing` tells it by the
global Claude sets then. If Claude renames that, such a name is lost as before in
its drawing, and as ours then has other words than Claude's, Claude's stays.

For shared styles use ordinary Mermaid classes, for example:

```mermaid
flowchart LR
  a[Subject] --> b[Effect]
  class a subject
  class b effect
```

The [diagram settings 0.5.0](diagram-settings.json) hold the light/dark palettes,
the quiet interval and deadline, eligible chart kinds, and limits on characters,
nodes, edges and the returned drawing. Explicit chart class definitions take
precedence within the allowed drawing vocabulary. Other diagrams, charts with
links or chart-level configuration, and over-limit charts stay native.

The engine comes from the pinned [manifest](diagram-engine/package.json)
and [lockfile](diagram-engine/package-lock.json). The first-party main-view
preload reads only the source on the chart's React fiber. If that representation
moves, CriomOS keeps the vendor drawing instead of looking for source elsewhere.
There is no access to the added bridge from the web page's script world.
The same main-view preload handles a detached thread's inherited first-party
origin. Its blank URL is not evidence of trust: the broker also requires the
actual first-party top-level opener. It records that frame at window creation,
before the vendor preload severs Chromium's native opener and preserves a
reference for the page. Local shells, foreign content, and frames
inside a page are outside this drawing path.

The [ELK gate](../../gates/claude-desktop-elk/default.nix) runs the packaged
Electron and archive hooks without signing in. It covers the 24-chart corpus,
failure fallback, cancellation, visibility and queue order, renderer heartbeat,
memory churn and the resource boundary. A separate run uses the packaged
vendor window manager and preload registration to open a detached thread, draw a
later chart in that same renderer, and recreate the synthetic thread in a new
app process. It also holds a drawing while a second window submits one,
and checks that each is submitted once and completes. This is not a test of
Claude's signed-in restoration state.
