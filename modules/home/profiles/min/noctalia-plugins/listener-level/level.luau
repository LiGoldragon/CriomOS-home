local jobs = {}
local connected = false
local active = { Recording = true, Transcribing = true, Waiting = true }
local phases = {
  Recording = true,
  Transcribing = true,
  Waiting = true,
  Delivered = true,
  Failed = true,
  Cancelled = true,
}

local function read_job(row)
  local id, phase = row:match("^%{%s*([%x]+)%s+(%a+)%s*%}$")
  if id and phases[phase] then
    return id, phase
  end
end

local function read_snapshot(list)
  local remaining = list:match("^%[(.*)%]$")
  if not remaining then return end
  local snapshot = {}
  while not remaining:match("^%s*$") do
    local row, rest = remaining:match("^%s*(%b{})(.*)$")
    if not row then return end
    local id, phase = read_job(row)
    if not id then return end
    snapshot[id] = active[phase] and phase or nil
    remaining = rest
  end
  return snapshot
end

function update()
  local recording, pending = false, 0
  for _, phase in pairs(jobs) do
    if phase == "Recording" then
      recording = true
    elseif phase == "Transcribing" or phase == "Waiting" then
      pending = pending + 1
    end
  end

  local label = "Listener offline"
  if connected then
    if recording then
      label = "Recording"
    elseif pending > 0 then
      label = "Transcribing (" .. pending .. ")"
    else
      label = "Listener"
    end
  end

  barWidget.render({
    type = "label",
    key = "listener-status",
    props = { text = label },
  })
end

local function consume(line)
  if line == "@DISCONNECTED@" then
    jobs = {}
    connected = false
  else
    local frame, payload = line:match("^Subscribed%.(%a+)%.(.*)$")
    if frame == "Opened" or frame == "Lagged" then
      local snapshot = read_snapshot(payload)
      if not snapshot then return end
      jobs = snapshot
      connected = true
    elseif frame == "Changed" and connected then
      local row = payload:match("^JobState%.(.*)$")
      local forgotten = payload:match("^Forgotten%.([%x]+)$")
      if row then
        local id, phase = read_job(row)
        if not id then return end
        jobs[id] = active[phase] and phase or nil
      elseif forgotten then
        jobs[forgotten] = nil
      else
        return
      end
    else
      return
    end
  end
  update()
end

-- The client presents a Datom, which can span lines for a long snapshot
-- or job state. Only these frames have structural delimiters in their payloads.
local lines, close
local function receive(line)
  if line == "@DISCONNECTED@" then
    lines, close = nil, nil
    consume(line)
    return
  end

  local frame, payload = line:match("^Subscribed%.(%a+)%.(.*)$")
  if frame then
    lines, close = nil, nil
    if (frame == "Opened" or frame == "Lagged") and payload:match("^%[") then
      lines, close = {}, "]"
    elseif frame == "Changed" and payload:match("^JobState%.%{") then
      lines, close = {}, "}"
    else
      consume(line)
      return
    end
  end

  if lines then
    table.insert(lines, line)
    if line:match("(%S)%s*$") == close then
      local complete = table.concat(lines, " ")
      lines, close = nil, nil
      consume(complete)
    end
  end
end

noctalia.runStream("@STATUS_STREAM@", receive)
update()
