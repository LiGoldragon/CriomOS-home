# Flowcharts in Claude Desktop

Claude draws first. Once a plain Mermaid flowchart or state diagram is visible and has stopped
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

State diagrams use ELK too. Each transition keeps its arrow, even when
it has no label. The words and counts of states and transitions must agree
with the original drawing. The script cuts lines around transition labels.

A state card fits its measured words, each row centred. The state settings
give ELK the space to reserve at each corner and the width at which to wrap a
transition. A composite retains the space ELK reserves for the transitions
as well as for the children. A note is measured once, not again as the title
of an invisible group. The title strip, the ground and notes have their own
light and dark colours under `states.theme`.

In a mind map the script leaves the native SVG alone when the boxes are
clear of one another. Otherwise the root stays put. A box moves with its
descendants, and the lines that join them keep their classes. The minimum
gap and the view margin are in `nativeLayout.mindmap`, in drawing units.

In sequences the script interrupts lifelines where the words stand and extends
the view to include the last name. On a kanban board it widens every card in
the column to match the widest, moving the columns to the right along with them.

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

A class gives a box its look, and the chart says only its name:

```mermaid
flowchart LR
  a[Subject] --> b[Effect]
  class a subject
  class b effect
```

The looks stand outside the build, in the user's own file
`~/.config/claude-diagrams/looks.json`. The app reads it while it runs and is told
of a change by the file system; the charts already on the screen take the new look.
When the file is missing as the app starts, it is made from the
[first looks](diagram-looks.json). A look sets `fill`, `stroke`, `stroke-width`,
`stroke-dasharray`, `color`, which is that of the words, and `line`, the colour that
a line takes with its end; each value is one
text, or one for `light` and one for `dark`. Nothing else may stand there, for
anything else would move the words. Of two classes on one box, the later in the
file wins where both set the same thing. A file that cannot be read leaves the
last good looks, also at the next start, and why it was refused stands beside it in
`looks.refused.txt`.

In flowcharts, mindmaps, state, class, entity, block and requirement charts a class is
given as Mermaid has it. It is given in every kind of chart by a line that Mermaid
reads as a comment, so that the chart stays whole where this script is not:

```mermaid
sequenceDiagram
  participant A as an asker
  participant B as the one asked
  A->>B: a question
  B-->>A: an answer
  %% class A subject
  %% class "a question" effect
  %% class #2 effect
```

What is named is a name in the chart, or its words in quotes, or, for a line, its
number, the first being `#1`; several stand with commas between them, and several
classes after one another. In a flowchart a line also bears a name of its own, as
`l1` in `a l1@--> b`, and then `class l1 effect` serves without the comment. A name that
is not in the chart is passed over.

[The marks](diagram-marks.js) find the parts in the finished drawing and tell them
apart by attributes, which the one stylesheet then reaches, also in the expanded view.
`marks` in the settings says for each kind where its boxes, lines and words stand;
a kind not named there, as the event model, takes no class. Where Claude's Mermaid
comes to draw a kind another way, that kind is plain and nothing else changes. Of a
line the look sets the colour; whether it is solid, dotted or thick stays its own, and
a thin one is drawn wide enough for its colour to show. A frame, a column and a field
of a chart take the fill faintly and the stroke in full, since what stands in them
has words of its own. Words that stand on no box, as in a tree, are given one.

A flowchart frame keeps its class whether a connector names it before or after
the class declaration. Its border takes the same `stroke-width` as a box.
A frame border and the body of a stick figure take `stroke`, not `line`.
The built-in looks include sol, luna, mars, mercury, jupiter, venus and saturn.

The looks stand above a `classDef` or `style` of the same box. They are not in an image
copied from the expanded view. What bears no class is not touched.

In a flowchart of ours a line without words is as long as one with the smallest word,
so that a dotted one shows its dots, and the cross of a thick line is larger than that
of a thin one. `lines` in the settings holds both.

A box opens what its `click` line names:

```mermaid
flowchart LR
  a[Draft] --> b[Page]
  click a "../spiritual/draft-0.1.0.md"
  click b "https://mermaid.js.org/"
```

In a state chart, Mermaid needs `href` or a second quoted string for the
tooltip. Use the state **identifier**, not the words shown in its place:

```mermaid
stateDiagram-v2
  state "the draft" as A
  A --> B: read
  click A href "../spiritual/draft-0.1.0.md"
  click B "https://mermaid.js.org/" "open"
```

Both forms go through the same check and opener as a flowchart. A file
that the app cannot open here keeps the ordinary name, without a link.

A web address goes to the browser, as any link of a chat. A file is written from the
file the chart stands in, or, in a chat, from the folder the session works in. It
opens as the app's own links to files do: by such a link to the same file where the
page has one, else by the function those links call. That function stands on
Claude's page under the name `fileOpener`, and the folder under `filePathResolver`,
or, in a session the app only shows, as one of remote control, under
`toFileMentionPath`. Where they are not found, and for a file outside that folder,
the box is plain. Nothing else opens, and nothing opens unpressed. In a page shown in
the preview, a pressed link to a file is taken in the same way, also in a chat popped
out to a window of its own. [The links](diagram-links.js) run in Claude's page.

In the expanded view of a chart its boxes open the same, also where it is zoomed in
and can be dragged: a press that does not move is a press of the box. A file closes
the view where it is a dialog, since it opens behind it.

What became of each link, and why a box is plain or a press was left to Claude, is
written in `~/.config/claude-diagrams/links.txt`, with the time and this version.

Where words stand on a line, the line is cut out. A drawing that would lose an
outline to a limit is left to Claude.

The [diagram settings 0.8.3](diagram-settings.json) hold the light/dark theme,
the quiet interval and deadline, eligible chart kinds, and limits on characters,
nodes, edges and the returned drawing. Other diagrams, charts with
chart-level configuration, and over-limit charts stay native.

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
