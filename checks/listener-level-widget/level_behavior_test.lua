local streams = {}
local rendered, bars
noctalia = {
  runStream = function(command, callback)
    assert(not streams[command])
    streams[command] = callback
  end,
}
barWidget = {
  render = function(tree)
    assert(tree.type == "row")
    assert(tree.children[1].type == "label")
    rendered = tree.children[1].props.text
    local meter = tree.children[2]
    assert(meter.type == "row" and meter.props.align == "end" and meter.props.height == 12)
    assert(#meter.children == 12)
    bars = {}
    for index, bar in ipairs(meter.children) do
      assert(bar.type == "box" and bar.props.width == 2)
      bars[index] = bar.props.height
    end
  end,
}
dofile(arg[1])
local consume = assert(streams["fixture-status-stream"])
local level = assert(streams["fixture-level-stream"])
assert(rendered == "Listener offline")

local function flat()
  for _, height in ipairs(bars) do assert(height == 2) end
end

flat()
level("Level.Opened.250")
flat()

local function expect(frame, text)
  consume(frame)
  assert(rendered == text, frame .. ": " .. rendered)
end

expect("Subscribed.Changed.JobState.{ ab Recording }", "Listener offline")
expect("Subscribed.Opened.[]", "Listener")
expect("Subscribed.Changed.JobState.{ ab Recording }", "Recording")
expect("Subscribed.Changed.JobState.{ cd Waiting }", "Recording")
expect("Subscribed.Changed.JobState.{ ab Transcribing }", "Transcribing (2)")
expect("Subscribed.Changed.JobState.{ cd Delivered }", "Transcribing (1)")
expect("Subscribed.Lagged.[ { ef Recording } { aa Failed } ]", "Recording")
expect("Subscribed.Changed.Forgotten.ef", "Listener")
expect("Subscribed.Lagged.[ { x Recording } ]", "Listener")
expect("ListenerDisconnected", "Listener offline")
expect("Subscribed.Opened.[ { ff Transcribing } ]", "Transcribing (1)")
expect("Subscribed.Lagged.[", "Transcribing (1)")
expect(" { aa Waiting }", "Transcribing (1)")
expect(" { cc Recording } ]", "Recording")
expect("Subscribed.Changed.JobState.{ cc", "Recording")
expect("   Delivered }", "Transcribing (1)")
expect("Subscribed.Lagged.[", "Transcribing (1)")
expect("ListenerDisconnected", "Listener offline")
expect(" { aa Recording } ]", "Listener offline")


expect("Subscribed.Opened.[ { ab Recording } ]", "Recording")
flat()
level("Level.Opened.1000")
assert(bars[12] == 12 and bars[11] == 2)
level("Level.Changed.100")
assert(math.abs(bars[12] - (2 + 10 * 2 / 3)) < 0.00001)
level("Level.Lagged.0")
assert(bars[12] == 2 and bars[11] > 2 and bars[10] == 12)
level("Level.Changed.1001")
level("Level.Changed.-1")
level("Level.Changed.2.0")
level("NotLevel.Changed.10")
assert(bars[10] == 12 and bars[12] == 2)
for _ = 1, 12 do level("Level.Changed.1000") end
for _, height in ipairs(bars) do assert(height == 12) end

level("ListenerDisconnected")
flat()
assert(rendered == "Recording")
level("Level.Changed.1000")
flat()
level("Level.Opened.1000")
assert(bars[12] == 12)
expect("Subscribed.Changed.JobState.{ ab Transcribing }", "Transcribing (1)")
flat()
level("Level.Changed.1000")
flat()
expect("Subscribed.Changed.JobState.{ cc Recording }", "Recording")
flat()
level("Level.Lagged.1000")
assert(bars[12] == 12)
expect("ListenerDisconnected", "Listener offline")
flat()
