local jobs = {}
local connected = false
local levels_connected = false
local peak = { amplified = 0, visible = 0 }
local motion_tick = 0
local flash, displayed_state, update_interval
local floor_db = @floorDb@
local weights = {}
for weight in ("@weights@"):gmatch("%S+") do
  table.insert(weights, tonumber(weight))
end
local active_priority = {}
local priority = 0
for phase in ("@activePriority@"):gmatch("%a+") do
  priority = priority + 1
  active_priority[phase] = priority
end
local terminal_fills = {
  Delivered = "@deliveredFill@",
  Failed = "@failedFill@",
  Cancelled = "@cancelledFill@",
}
local active_fills = {
  Recording = "@recordingFill@",
  Transcribing = "@transcribingFill@",
  Waiting = "@waitingFill@",
}

local function read_job(row)
  local id, phase = row:match("^%{%s*([%x]+)%s+(%a+)%s*%}$")
  if id and (active_priority[phase] or terminal_fills[phase]) then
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
    table.insert(snapshot, { id = id, phase = phase })
    remaining = rest
  end
  return snapshot
end

local function amplify(level)
  if level == 0 then return 0 end
  local decibels = 20 * math.log(level / 1000) / math.log(10)
  return math.max(0, (decibels - floor_db) / -floor_db)
end

local function paint(fill, height_at)
  local bars = {}
  for index, weight in ipairs(weights) do
    bars[index] = {
      type = "box", key = "bar-" .. index,
      props = {
        width = @barWidth@,
        radius = @barRadius@,
        height = height_at(index, weight),
        fill = fill,
      },
    }
  end
  barWidget.render({
    type = "row",
    key = "listener-levels",
    props = { align = "center", gap = @barGap@, height = @rowHeight@ },
    children = bars,
  })
end

local function paint_recording()
  paint(active_fills.Recording, function(_, weight)
    return math.floor(@restHeight@ + peak.visible * @recordingGrowth@ * weight + 0.5)
  end)
end

local function clear_peak()
  peak.amplified, peak.visible, peak.at = 0, 0, nil
end

local function accept_peak(amplified, decay)
  local visible = math.max(amplified, peak.visible * decay)
  peak.visible = visible >= @peakCutoff@ and visible or 0
end

local function visible_state()
  if not connected then return "Offline" end
  local best
  for _, phase in pairs(jobs) do
    if not best or active_priority[phase] < active_priority[best] then
      best = phase
    end
  end
  return best or (flash and flash.phase) or "Idle"
end

local function refresh()
  local now = noctalia.nowMs()
  if flash and now >= flash.deadline then flash = nil end

  local state = visible_state()
  local interval = @idleIntervalMs@
  if displayed_state == "Recording" and state ~= "Recording" then clear_peak() end
  if state == "Recording" then
    interval = @peakIntervalMs@
    if displayed_state ~= state then paint_recording() end
  elseif active_fills[state] then
    interval = @motionIntervalMs@
    paint(active_fills[state], function(index, weight)
      local wave = math.sin(motion_tick * @motionPhaseStep@ + index) + 1
      return @motionBaseHeight@ + wave * @motionAmplitude@ * weight
    end)
  elseif terminal_fills[state] then
    interval = flash.deadline - now
    if displayed_state ~= state then
      paint(terminal_fills[state], function() return @flashHeight@ end)
    end
  elseif displayed_state ~= state then
    local fill = state == "Idle" and "@idleFill@" or "@offlineFill@"
    paint(fill, function() return @restHeight@ end)
  end
  displayed_state = state

  if update_interval ~= interval then
    noctalia.setUpdateInterval(interval)
    update_interval = interval
  end
end

function update()
  if displayed_state == "Recording" then
    if peak.at then
      local stale = noctalia.nowMs() - peak.at > @peakStaleMs@
      local previous = peak.visible
      accept_peak(stale and 0 or peak.amplified, stale and @peakStaleDecay@ or @peakFreshDecay@)
      if peak.visible ~= previous then paint_recording() end
    end
  elseif active_fills[displayed_state] then
    motion_tick = motion_tick + 1
  end
  refresh()
end

local function remember_terminal(phase)
  flash = { phase = phase, deadline = noctalia.nowMs() + @flashHoldMs@ }
end

local function adopt_snapshot(frame, snapshot)
  if frame == "Opened" then
    flash = nil
    clear_peak()
  end
  local current = {}
  for _, job in ipairs(snapshot) do
    if active_priority[job.phase] then
      current[job.id] = job.phase
    elseif frame == "Lagged" and jobs[job.id] then
      -- Flash only a transition from a previously observed active job.
      remember_terminal(job.phase)
    end
  end
  jobs = current
  connected = true
  -- An Opened snapshot clears a previous recording's peak.
  if frame == "Opened" then displayed_state = nil end
end

local function consume(line)
  if line == "@DISCONNECTED@" then
    jobs = {}
    flash = nil
    connected = false
    clear_peak()
  else
    local frame, payload = line:match("^Subscribed%.(%a+)%.(.*)$")
    if frame == "Opened" or frame == "Lagged" then
      local snapshot = read_snapshot(payload)
      if not snapshot then return end
      adopt_snapshot(frame, snapshot)
    elseif frame == "Changed" and connected then
      local row = payload:match("^JobState%.(.*)$")
      local forgotten = payload:match("^Forgotten%.([%x]+)$")
      if row then
        local id, phase = read_job(row)
        if not id then return end
        jobs[id] = active_priority[phase] and phase or nil
        if terminal_fills[phase] then remember_terminal(phase) end
      elseif forgotten then
        jobs[forgotten] = nil
      else
        return
      end
    else
      return
    end
  end
  refresh()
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

local function receive_level(line)
  if line == "@DISCONNECTED@" then
    levels_connected = false
    clear_peak()
    if displayed_state == "Recording" then paint_recording() end
    return
  end

  local frame, literal = line:match("^Level%.(%a+)%.(%d+)$")
  local level = tonumber(literal)
  if not level or level > 1000 then return end
  if frame == "Opened" then
    levels_connected = true
    clear_peak()
  elseif not levels_connected or (frame ~= "Changed" and frame ~= "Lagged") then
    return
  end

  if displayed_state == "Recording" then
    peak.amplified, peak.at = amplify(level), noctalia.nowMs()
    accept_peak(peak.amplified, @peakSampleDecay@)
    paint_recording()
  end
end

noctalia.runStream("@STATUS_STREAM@", receive)
noctalia.runStream("@LEVEL_STREAM@", receive_level)
refresh()
