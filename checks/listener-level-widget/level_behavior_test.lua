local streams = {}
local clock, interval, renders = 0, nil, 0
local fill, bars
noctalia = {
  runStream = function(command, callback)
    assert(not streams[command])
    streams[command] = callback
  end,
  nowMs = function() return clock end,
  setUpdateInterval = function(milliseconds)
    assert(milliseconds > 0)
    interval = milliseconds
  end,
}
barWidget = {
  render = function(tree)
    renders = renders + 1
    assert(tree.type == "row" and tree.props.align == "center")
    assert(tree.props.gap == 2 and tree.props.height == 22)
    assert(#tree.children == 5)
    fill = tree.children[1].props.fill
    bars = {}
    for index, bar in ipairs(tree.children) do
      assert(bar.type == "box" and not bar.children and not bar.props.text)
      assert(bar.props.width == 3 and bar.props.radius == 1.5 and bar.props.fill == fill)
      assert(bar.props.height >= 4 and bar.props.height <= 20)
      bars[index] = bar.props.height
    end
  end,
}
dofile(arg[1])
local consume = assert(streams["fixture-status-stream"])
local level = assert(streams["fixture-level-stream"])
local function flat(expected)
  for _, height in ipairs(bars) do assert(height == expected) end
end
local function expect(color, height)
  assert(fill == color, "expected " .. color .. ", got " .. fill)
  if height then flat(height) end
end
local function frame(message, color, height)
  consume(message)
  expect(color, height)
end
local function tick(milliseconds)
  clock = clock + milliseconds
  update()
end
local offline, idle, recording, transcribing, waiting =
  "#374151", "#6b7280", "#ef4444", "#facc15", "#f59e0b"
local delivered, cancelled, failed = "#22c55e", "#38bdf8", "#ef4444"

expect(offline, 4)
assert(interval == 1000)
local initial_renders = renders
tick(interval)
assert(renders == initial_renders)
level("Level.Opened.250")
expect(offline, 4)

frame("Subscribed.Changed.JobState.{ ab Recording }", offline, 4)
frame("Subscribed.Opened.[ { ab Delivered } { cd Failed } { ef Cancelled } ]", idle, 4)
frame("Subscribed.Lagged.[ { ab Failed } { cd Cancelled } ]", idle, 4)
frame("Subscribed.Changed.JobState.{ cd Waiting }", waiting)
assert(interval == 110 and bars[1] ~= bars[2])
local function motion(tick_number)
  for index, weight in ipairs({0.48, 0.76, 1.0, 0.76, 0.48}) do
    local height = 7 + (math.sin(tick_number * 0.9 + index) + 1) * 4 * weight
    assert(math.abs(bars[index] - height) < 0.00001)
  end
end
motion(0)
tick(interval)
motion(1)
frame("Subscribed.Changed.JobState.{ ab Transcribing }", transcribing)
frame("Subscribed.Changed.JobState.{ cd Waiting }", transcribing)
frame("Subscribed.Changed.JobState.{ ef Recording }", recording, 4)
assert(interval == 70)

-- The latest sample occupies the whole bell. It never moves left.
local function bell(visible)
  for index, weight in ipairs({0.48, 0.76, 1.0, 0.76, 0.48}) do
    assert(bars[index] == math.floor(4 + visible * 16 * weight + 0.5))
  end
end
level("Level.Opened.1000")
bell(1)
assert(table.concat(bars, ",") == "12,16,20,16,12")
level("Level.Changed.100")
bell(2 / 3)
level("Level.Lagged.0")
local held = (2 / 3) * 0.55
bell(held)
level("Level.Changed.1001")
level("Level.Changed.-1")
level("Level.Changed.2.0")
level("NotLevel.Changed.10")
bell(held)
tick(70)
held = held * 0.88
bell(held)
tick(380)
held = held * 0.88
bell(held)
tick(1)
held = held * 0.72
bell(held)
for _ = 1, 14 do tick(70) end
flat(4)

-- A sustained latest sample is the fresh floor, but expires when stale.
level("Level.Changed.1000")
tick(450)
bell(1)
tick(70)
bell(0.72)
level("Level.Changed.1")
bell(0.72 * 0.55)
level("ListenerDisconnected")
expect(recording, 4)
level("Level.Changed.1000")
flat(4)
level("Level.Opened.1000")
bell(1)

-- An active job outranks any flash; an unexpired flash survives Forgotten.
frame("Subscribed.Changed.JobState.{ ef Delivered }", transcribing)
tick(110)
frame("Subscribed.Changed.Forgotten.ab", waiting)
frame("Subscribed.Changed.Forgotten.ef", waiting)
frame("Subscribed.Changed.Forgotten.cd", delivered, 12)
assert(interval == 590)
tick(589)
expect(delivered, 12)
tick(1)
expect(idle, 4)
assert(interval == 1000)
local idle_renders = renders
tick(interval)
assert(renders == idle_renders)

-- Multiline status frames and expiry even if the flash has never been visible.
frame("Subscribed.Lagged.[", idle, 4)
frame(" { ab Recording }", idle, 4)
frame(" { cd Waiting } ]", recording, 4)
frame("Subscribed.Changed.JobState.{ cd", recording, 4)
frame("   Cancelled }", recording, 4)
tick(701)
frame("Subscribed.Changed.Forgotten.ab", idle, 4)

-- Lagged reflects a terminal state only for a previously observed active job.
frame("Subscribed.Changed.JobState.{ ab Transcribing }", transcribing)
frame("Subscribed.Lagged.[ { ab Cancelled } ]", cancelled, 12)
assert(interval == 700)
frame("Subscribed.Changed.Forgotten.ab", cancelled, 12)
tick(700)
expect(idle, 4)
frame("Subscribed.Changed.JobState.{ ab Waiting }", waiting)
frame("Subscribed.Lagged.[ { cd Failed } ]", idle, 4)
frame("Subscribed.Changed.JobState.{ ab Recording }", recording, 4)
frame("Subscribed.Lagged.[ { x Failed } ]", recording, 4)
frame("Subscribed.Changed.JobState.{ ab Failed }", failed, 12)
assert(interval == 700)

-- Disconnect erases both remembered transitions and incomplete snapshots.
frame("Subscribed.Lagged.[", failed, 12)
frame("ListenerDisconnected", offline, 4)
frame(" { ab Recording } ]", offline, 4)
frame("Subscribed.Opened.[ { ab Failed } ]", idle, 4)
frame("Subscribed.Changed.JobState.{ ab Recording }", recording, 4)
level("Level.Changed.1000")
bell(1)
frame("Subscribed.Opened.[ { ab Recording } ]", recording, 4)
frame("ListenerDisconnected", offline, 4)
