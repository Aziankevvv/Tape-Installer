-- Crystal Chest <-> Computronics Tape Drive, Tekkit SMP 1.12.2 / Plethora.
-- Companion to tape_install. Never writes audio or changes a cassette label.
local args = {...}
local config = "/tape_swap.cfg"
local lightConfig = "/tape_swap_lights.cfg"
local lightEvent = "rouge_tape_lights_stop"
local sides = {left=true,right=true,back=true,front=true,top=true,bottom=true}
local function fail(msg) error(msg, 0) end
local function help()
  print("tape_swap config KISTE LAUFWERK")
  print("tape_swap check | list | eject")
  print("tape_swap SLOT [48|96]")
  print("tape_swap playlist [48|96] [once]")
  print("tape_swap shuffle [48|96] [once]")
  print('tape_swap timing "Kassettenlabel" MM:SS [48|96]')
  print("tape_swap       (Auswahlmenue)")
  print("tape_swap lights SEITE [BPM] | lights off")
end
local command = args[1]
if command == "help" then help(); return end
local function openDevices(chestName, driveName)
  if not chestName or not driveName or chestName == driveName then
    fail("Zwei verschiedene Netzwerknamen angeben. Siehe peripherals.")
  end
  local chest = peripheral.wrap(chestName)
  local drive = peripheral.wrap(driveName)
  if not chest or not drive then
    fail("Kiste oder Laufwerk fehlt im Netz. Modems und peripherals pruefen.")
  end
  for _, name in ipairs({"size", "list", "pushItems", "pullItems"}) do
    if type(chest[name]) ~= "function" then
      fail("Kiste: Plethora-Methode fehlt: " .. name)
    end
  end
  for _, name in ipairs({"isReady", "stop", "seek", "getSize", "play"}) do
    if type(drive[name]) ~= "function" then
      fail("Das Ziel ist kein ansprechbares Computronics Tape Drive: " .. name)
    end
  end
  if type(chest.getTransferLocations) == "function" then
    local routes = chest.getTransferLocations()
    local found = false
    for _, name in pairs(routes) do
      if name == driveName then found = true; break end
    end
    if not found then
      fail("Tape Drive ist kein Transferziel der Kiste. Beide als Netzwerkgeraete anschliessen.")
    end
  end
  return chest, drive
end
local function cassette(item)
  return type(item) == "table" and item.name == "computronics:tape"
end
local function tapeName(drive)
  if drive.getLabel then
    local ok, label = pcall(drive.getLabel)
    if ok and type(label) == "string" and label ~= "" then return label end
  end
  return "Kassette"
end
local function storedName(chest, slot)
  if chest.getItemMeta then
    local ok, item = pcall(chest.getItemMeta, slot)
    if ok and type(item) == "table" then
      for _, title in ipairs({item.label or "", item.displayName or ""}) do
        if type(title) == "string" and title ~= "" then return title end
      end
    end
  end
  return "Kassette"
end
local function getLightConfig()
  local f = fs.open(lightConfig, "r")
  if not f then return end
  local side, bpm = f.readLine(), tonumber(f.readLine())
  f.close()
  if sides[side] and bpm and bpm >= 30 and bpm <= 240 then return side, bpm end
end

local function stopLights(side)
  os.queueEvent(lightEvent, side)
  redstone.setBundledOutput(side, 0)
end

local function watchLights(side, bpm, name)
  if not sides[side] or not bpm or bpm ~= bpm or bpm < 30 or bpm > 240 or not name then
    fail("Ungueltige Lichtkonfiguration.")
  end
  local channels = {colors.red, colors.cyan, colors.blue, colors.green, colors.white, colors.magenta}
  local function playing()
    local ok, value = pcall(function()
      local drive = peripheral.wrap(name)
      if not drive or not drive.getState or not drive.isReady() then return false end
      if tostring(drive.getState()):lower() ~= "playing" then return false end
      return not drive.isEnd or not drive.isEnd()
    end)
    return ok and value
  end
  local timer = os.startTimer(0.1)
  -- A new watcher replaces any previous one on this side, and stops the old standalone show.
  os.queueEvent(lightEvent, side, timer)
  os.queueEvent("rouge_disco_stop", side)
  local function loop()
    while true do
      local event, value, caller = os.pullEventRaw()
      if event == "terminate" or (event == lightEvent and value == side and caller ~= timer) then
        return
      end
      if event == "timer" and value == timer then break end
    end
    local output, started = 0, nil
    redstone.setBundledOutput(side, 0)
    while true do
      local now = os.clock()
      local desired = 0
      if playing() then
        started = started or now
        desired = channels[math.floor((now - started) * bpm / 60) % #channels + 1]
      else
        started = nil
      end
      if desired ~= output then
        redstone.setBundledOutput(side, desired)
        output = desired
      end
      local step = os.startTimer(0.1)
      while true do
        local event, value = os.pullEventRaw()
        if event == "terminate" or (event == lightEvent and value == side) then return end
        if event == "timer" and value == step then break end
      end
    end
  end
  local ok, err = pcall(loop)
  redstone.setBundledOutput(side, 0)
  if not ok then fail(err) end
end

local function startLights(driveName, drive)
  local side, bpm = getLightConfig()
  if not side then return end
  if type(drive.getState) ~= "function" then
    print("Licht nicht gestartet: Tape Drive meldet keinen Wiedergabestatus.")
    return
  end
  if not shell.openTab then
    print("Automatisches Licht benoetigt den Advanced Computer mit Multishell.")
    return
  end
  local program = shell.getRunningProgram()
  if program:sub(1,1) ~= "/" then program = "/" .. program end
  local ok, tab = pcall(shell.openTab, program, "_lights", side, tostring(bpm), driveName)
  if not ok or not tab then print("Licht-Tab konnte nicht gestartet werden.") end
end

-- DFPWM has no embedded end-of-song or sample-rate metadata. A saved timing
-- is keyed by the exact cassette label, not a mutable chest slot.
local timingPath = "/tape_swap_timing.cfg"
local function parseRate(v)
  local n = tonumber(v)
  if n == 48 or n == 96 then return n end
end
local function readTimings()
  local f = fs.open(timingPath, "r")
  if not f then return {} end
  local raw = f.readAll(); f.close()
  local ok, t = pcall(textutils.unserialize, raw)
  if ok and type(t) == "table" then return t end
  fail("Timing-Datei ungueltig: " .. timingPath)
end
local function parseDuration(v)
  if type(v) ~= "string" then return nil end
  local a,b = v:match("^(%d+):(%d%d)$")
  if a and tonumber(b) < 60 then
    local seconds=tonumber(a)*60+tonumber(b)
    if seconds > 0 and seconds <= 128*60 then return seconds end
  end
end
local function trackInfo(drive, defaultRate, timings)
  local label = tapeName(drive)
  local entry = timings[label]
  local rate, duration
  if type(entry) == "table" then
    rate = parseRate(entry.rate)
    if type(entry.seconds) == "number" and entry.seconds>0 and entry.seconds<=7680 then duration=entry.seconds end
  end
  rate = rate or parseRate(label:match("%[(%d+)k[Hh]?[Zz]?%]")) or defaultRate
  duration = duration or parseDuration(label:match("%[(%d+:%d%d)%]"))
  local bytesPerSecond = rate*125
  if duration then duration = math.min(duration,drive.getSize()/bytesPerSecond) end
  return label,rate,duration,bytesPerSecond
end
local function returnTape(chest, drive, driveName, preferred)
  if not drive.isReady() then return nil end
  local items = chest.list()
  local slot = preferred
  if slot then
    if items[slot] then fail("Rueckgabe-Slot "..slot.." belegt. Kassette bleibt im Laufwerk.") end
  else
    for i=1,chest.size() do if not items[i] then slot=i; break end end
    if not slot then fail("Lass mindestens einen freien Slot in der Crystal Chest.") end
  end
  drive.stop()
  local ok, count = pcall(chest.pullItems, driveName, 1, 1, slot)
  if not ok or count ~= 1 or drive.isReady() or not cassette(chest.list()[slot]) then
    fail("Auswurf unsicher. Bitte Laufwerk und Kisten-Slot "..slot.." pruefen. Kein erneuter Transfer.")
  end
  print("Kassette zurueck in Slot "..slot..".")
  return slot
end
local function loadTape(chest, drive, driveName, slot, parked)
  if drive.isReady() then fail("Laufwerk ist nicht leer.") end
  if not cassette(chest.list()[slot]) then fail("Keine Kassette in Slot "..slot..".") end
  local ok, count = pcall(chest.pushItems, driveName, slot, 1, 1)
  if not ok or count ~= 1 then
    local rolledBack = false
    if parked and ok and count==0 and not drive.isReady() and cassette(chest.list()[parked]) then
      local returned,moved=pcall(chest.pushItems,driveName,parked,1,1)
      rolledBack=returned and moved==1 and drive.isReady()
    end
    fail("Einlegen fehlgeschlagen."..(rolledBack and " Alte Kassette wieder eingelegt." or " Kiste und Laufwerk pruefen."))
  end
  if not drive.isReady() or chest.list()[slot] then
    fail("Transfer gemeldet, aber Inventar unklar. Bitte Kiste und Laufwerk pruefen.")
  end
end
local function playTape(drive, defaultRate, timings)
  if type(drive.setSpeed) ~= "function" then fail("Tape Drive: setSpeed fehlt.") end
  local label,rate,duration,bps = trackInfo(drive,defaultRate,timings)
  drive.seek(-drive.getSize())
  if drive.setSpeed(rate/48)==false then fail("Wiedergabegeschwindigkeit konnte nicht gesetzt werden.") end
  if drive.play()==false then fail("Wiedergabe nicht gestartet. Taste am Laufwerk pruefen.") end
  print("Spielt: "..label.." ("..rate.." kHz)")
  return label,duration,bps
end
local function listen(drive,label,duration,bps)
  local started=os.clock()
  local endSeen=nil
  while true do
    if not drive.isReady() or tapeName(drive)~=label then fail("Kassette wurde waehrend Wiedergabe geaendert.") end
    local now=os.clock()
    local state=tostring(drive.getState()):upper()
    local ending=drive.isEnd()
    local position=type(drive.getPosition)=="function" and drive.getPosition() or nil
    if duration and ((type(position)=="number" and position>=math.floor(duration*bps)) or
      (type(position)~="number" and now-started>=duration)) then return "next" end
    if ending then
      endSeen=endSeen or now
      if state~="PLAYING" or now-endSeen>=0.35 then return "next" end
    else
      endSeen=nil
      if state~="PLAYING" and now-started>0.75 then return "quit" end
    end
    local timer=os.startTimer(0.25)
    while true do
      local event,value=os.pullEventRaw()
      if event=="terminate" or (event=="char" and value:lower()=="q") then return "quit" end
      if event=="char" and value:lower()=="n" then return "next" end
      if event=="timer" and value==timer then break end
    end
  end
end
local function playlist(chest,drive,chestName,driveName,shuffle,rate,once,timings)
  for _,method in ipairs({"getState","isEnd","setSpeed"}) do
    if type(drive[method])~="function" then fail("Playlist braucht Tape-Drive-Methode: "..method) end
  end
  print((shuffle and "Shuffle" or "Playlist").." | "..rate.." kHz Standard | N = Next, Q = Stop")
  print("Kiste und Laufwerk waehrend der Wiedergabe nicht manuell bedienen.")
  if drive.isReady() then returnTape(chest,drive,driveName) end
  local last
  local side=getLightConfig()
  local ok,err=pcall(function()
    local lightsStarted=false
    repeat
      local list,slots=chest.list(),{}
      for i=1,chest.size() do if cassette(list[i]) then slots[#slots+1]=i end end
      if #slots==0 then print("Keine Kassetten in der Crystal Chest."); return end
      if shuffle then
        for i=#slots,2,-1 do local j=math.random(i); slots[i],slots[j]=slots[j],slots[i] end
        if #slots>1 and slots[1]==last then slots[1],slots[2]=slots[2],slots[1] end
      end
      for i,slot in ipairs(slots) do
        print(("%d/%d | Slot %d"):format(i,#slots,slot))
        loadTape(chest,drive,driveName,slot)
        local label,duration,bps=playTape(drive,rate,timings)
        if not duration then print("Keine Titellaenge bekannt: spielt bis Bandende (N zum Ueberspringen).") end
        if not lightsStarted then startLights(driveName,drive); lightsStarted=true end
        local action=listen(drive,label,duration,bps)
        -- Return to the *same* slot, keeping ordered playlists stable.
        -- A changed or occupied slot stops the queue without guessing.
        returnTape(chest,drive,driveName,slot)
        last=slot
        if action=="quit" then print("Playlist gestoppt."); return end
      end
    until once
    print("Playlist fertig.")
  end)
  if side then stopLights(side) end
  if not ok then
    -- Keep uncertain inventory transfers untouched, but stop playback.
    pcall(drive.stop)
    fail(err)
  end
end

local function main()
  if command == "_lights" then
    watchLights(args[2], tonumber(args[3]), args[4])
    return
  end
  if command == "lights" and args[2] == "off" then
    local side = getLightConfig()
    if side then stopLights(side); fs.delete(lightConfig) end
    print("Disco-Licht deaktiviert.")
    return
  end
  if command == "config" then
    openDevices(args[2], args[3])
    local f = assert(fs.open(config, "w"))
    f.writeLine(args[2]); f.writeLine(args[3]); f.close()
    print("Gespeichert. Naechster Schritt: tape_swap")
    return
  end
  local f = fs.open(config, "r")
  if not f then help(); return fail("Erst die Namen aus peripherals mit config speichern.") end
  local chestName, driveName = f.readLine(), f.readLine()
  f.close()
  local chest, drive = openDevices(chestName, driveName)
  if command == "lights" then
    local side, bpm = args[2], (args[3] and tonumber(args[3]) or (not args[3] and 150))
    if not sides[side] or not bpm or bpm ~= bpm or bpm < 30 or bpm > 240 then
      fail("Beispiel: tape_swap lights left 150 (Tempo: 30-240 BPM)")
    end
    if not shell.openTab then fail("Automatisches Licht benoetigt einen Advanced Computer mit Multishell.") end
    if type(drive.getState) ~= "function" then fail("Das Tape Drive meldet keinen Wiedergabestatus (getState fehlt).") end
    local oldSide = getLightConfig()
    if oldSide and oldSide ~= side then stopLights(oldSide) end
    local light = assert(fs.open(lightConfig, "w"))
    light.writeLine(side); light.writeLine(tostring(bpm)); light.close()
    print("Licht an " .. side .. " gespeichert: " .. bpm .. " BPM.")
    startLights(driveName, drive)
    return
  end
  if command == "check" then
    print("Kiste: " .. chestName .. " (" .. chest.size() .. " Slots)")
    print("Laufwerk: " .. driveName)
    print(drive.isReady() and ("Eingelegt: " .. tapeName(drive)) or "Laufwerk ist leer.")
    print("Verbindung erkannt. Item-Transfer separat mit einer Kassette testen.")
    return
  end
  if not command or command == "list" then
    local items = chest.list()
    local lines = {drive.isReady() and ("Im Laufwerk: " .. tapeName(drive)) or "Laufwerk leer.",
      "Kassetten in der Crystal Chest:"}
    local found = false
    for slot = 1, chest.size() do
      if cassette(items[slot]) then
        lines[#lines+1] = ("%3d  %s"):format(slot, storedName(chest, slot))
        found = true
      end
    end
    if not found then lines[#lines+1] = "(keine)" end
    local listing = table.concat(lines, "\n")
    if textutils and textutils.pagedPrint then textutils.pagedPrint(listing) else print(listing) end
    if command == "list" then return end
    write("Kisten-Slot | playlist | shuffle | eject | Enter = Ende: ")
    command = (read() or ""):match("^%s*(.-)%s*$")
    if command == "" then return end
  end
  if command == "timing" then
    local label,seconds,rate=args[2],parseDuration(args[3]),parseRate(args[4] or "96")
    if not label or label=="" or not seconds or not rate then
      fail('Beispiel: tape_swap timing "Song Name" 3:45 96')
    end
    local timings=readTimings()
    timings[label]={seconds=seconds,rate=rate}
    local f=assert(fs.open(timingPath,"w")); f.write(textutils.serialize(timings)); f.close()
    print("Gespeichert: "..label.." | "..args[3].." | "..rate.." kHz")
    return
  end
  if command=="playlist" or command=="shuffle" then
    local rate,once=96,false
    for i=2,#args do
      if args[i]=="once" then once=true
      elseif parseRate(args[i]) then rate=parseRate(args[i])
      else fail("Erlaubt: 48, 96, once") end
    end
    return playlist(chest,drive,chestName,driveName,command=="shuffle",rate,once,readTimings())
  end
  local eject=command=="eject"
  local slot=tonumber(command)
  local rate=parseRate(args[2] or "96")
  if not eject then
    if not rate then fail("Samplerate muss 48 oder 96 sein.") end
    if not slot or slot<1 or slot>chest.size() or slot%1~=0 then fail("Ungueltiger Kisten-Slot. Siehe tape_swap list.") end
    if not cassette(chest.list()[slot]) then fail("In dem Slot liegt keine Computronics-Kassette.") end
  end
  local timings=not eject and readTimings() or nil
  local parked=returnTape(chest,drive,driveName)
  if eject then
    if not parked then print("Das Laufwerk ist schon leer.") end
    return
  end
  loadTape(chest,drive,driveName,slot,parked)
  playTape(drive,rate,timings)
  startLights(driveName,drive)
end
local ok, message = pcall(main)
if not ok then
  if printError then printError(tostring(message)) else print(tostring(message)) end
end
