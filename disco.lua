-- Project Red Bundled Cable / CC:Tweaked 1.89.2.
-- Use a dedicated output side: the program controls its whole bundled mask.
local args = {...}
local rs = redstone
local c = colors
local stopEvent = "rouge_disco_stop"
local sides = {left=true, right=true, back=true, front=true, top=true, bottom=true}
local names = {
  "white","orange","magenta","lightBlue","yellow","lime","pink","gray",
  "lightGray","cyan","purple","blue","brown","green","red","black"
}
local channels = {}
for _, name in ipairs(names) do channels[name:lower()] = c[name] end
local function help()
  print("disco test SEITE FARBE")
  print("disco start SEITE [BPM] [mix|chase|wave|bounce] [FARBEN...]")
  print("disco stop SEITE")
  print("Beispiel: bg disco start left 150 mix red blue purple cyan")
  print("Kanalfarben: " .. table.concat(names, " "))
end
local function fail(message) error(message, 0) end
local function waitFor(seconds, side)
  local timer = os.startTimer(seconds)
  while true do
    local event, value = os.pullEventRaw()
    if event == "terminate" or (event == stopEvent and value == side) then
      if os.cancelTimer then os.cancelTimer(timer) end
      return false
    end
    if event == "timer" and value == timer then return true end
  end
end
local function run()
  local command = args[1]
  if not command or command == "help" then help(); return end
  if command ~= "start" and command ~= "stop" and command ~= "test" then
    fail("Unbekannter Befehl. Siehe disco help.")
  end
  local side = args[2]
  if not sides[side] then fail("Seite: left, right, back, front, top oder bottom.") end
  if type(rs.setBundledOutput) ~= "function" then fail("Bundled-Redstone-API ist nicht verfuegbar.") end
  if command == "stop" then
    os.queueEvent(stopEvent, side)
    rs.setBundledOutput(side, 0)
    print("Disco aus: " .. side)
    return
  end

  local mask, pattern, interval, selected
  if command == "test" then
    mask = channels[(args[3] or "red"):lower()]
    if not mask then fail("Unbekannte Kanalfarbe. Siehe disco help.") end
  else
    local bpm = args[3] and tonumber(args[3]) or (not args[3] and 150)
    if not bpm or bpm ~= bpm or bpm < 30 or bpm > 240 then fail("BPM muss zwischen 30 und 240 liegen.") end
    interval = 60 / bpm
    pattern = (args[4] or "mix"):lower()
    if pattern ~= "mix" and pattern ~= "chase" and pattern ~= "wave" and pattern ~= "bounce" then
      fail("Muster: mix, chase, wave oder bounce.")
    end
    selected = {}
    local used = {}
    local requested = {}
    for i = 5, #args do requested[#requested + 1] = args[i] end
    if #requested == 0 then requested = {"red", "purple", "blue", "cyan", "magenta", "orange"} end
    for _, name in ipairs(requested) do
      local color = channels[name:lower()]
      if not color then fail("Unbekannte Kanalfarbe: " .. name) end
      if not used[color] then
        selected[#selected + 1] = color
        used[color] = true
      end
    end
  end

  -- On the same side replace an existing Disco instance, not a different side.
  -- Allow it to process the stop event and clear its output before we take over.
  local transition = os.startTimer(0.1)
  os.queueEvent(stopEvent, side, transition)
  while true do
    local event, value, caller = os.pullEventRaw()
    if event == "terminate" or (event == stopEvent and value == side and caller ~= transition) then return end
    if event == "timer" and value == transition then break end
  end
  local ok, err = pcall(function()
    if command == "test" then
      print("Kanaltest: " .. (args[3] or "red") .. " an " .. side .. " (4 s)")
      rs.setBundledOutput(side, mask)
      waitFor(4, side)
      return
    end

    local frame = 0
    local n = #selected
    local function step(mode, k)
      local index = k % n + 1
      if mode == "wave" and n > 1 then
        return c.combine(selected[index], selected[index % n + 1])
      elseif mode == "bounce" and n > 1 then
        local edge = n - 1
        local phase = k % (2 * edge)
        return selected[(phase <= edge and phase or 2 * edge - phase) + 1]
      end
      return selected[index]
    end
    print("Disco: " .. side .. " / " .. tostring(args[3] or 150) .. " BPM / " .. pattern)
    print("Stopp: Strg+T oder disco stop " .. side)
    local deadline = os.clock()
    repeat
      local mode = pattern
      if pattern == "mix" then
        mode = ({"chase", "wave", "bounce"})[math.floor(frame / 8) % 3 + 1]
      end
      rs.setBundledOutput(side, step(mode, frame))
      frame = frame + 1
      deadline = deadline + interval
      local now = os.clock()
      if deadline < now then deadline = now + interval end
    until not waitFor(math.max(0.05, deadline - now), side)
  end)
  rs.setBundledOutput(side, 0)
  if not ok then fail(err) end
end
local ok, err = pcall(run)
if not ok then printError(tostring(err)) end
