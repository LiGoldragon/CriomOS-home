local consume
local rendered
noctalia = {
  runStream = function(command, callback)
    assert(command == "fixture-status-stream")
    assert(not consume)
    consume = callback
  end,
}
barWidget = { render = function(tree) rendered = tree.props.text end }
dofile(arg[1])
assert(rendered == "Listener offline")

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
