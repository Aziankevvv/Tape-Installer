-- Crystal Chest <-> Computronics Tape Drive, Tekkit SMP 1.12.2 / Plethora.
-- Companion to tape_install. Never writes audio or changes a cassette label.
local args = {...}
local config = "/tape_swap.cfg"
local function fail(msg) error(msg, 0) end
local function help()
  print("tape_swap config KISTE LAUFWERK")
  print("tape_swap check | list | eject")
  print("tape_swap SLOT")
  print("tape_swap       (Auswahlmenue)")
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
local function main()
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
    write("Kisten-Slot | eject | Enter = Ende: ")
    command = (read() or ""):match("^%s*(.-)%s*$")
    if command == "" then return end
  end
  local eject = command == "eject"
  local slot = tonumber(command)
  local size = chest.size()
  local items = chest.list()
  if not eject then
    if not slot or slot < 1 or slot > size or slot % 1 ~= 0 then
      return fail("Ungueltiger Kisten-Slot. Siehe tape_swap list.")
    end
    if not cassette(items[slot]) then return fail("In dem Slot liegt keine Computronics-Kassette.") end
  end
  local parked
  if drive.isReady() then
    for i = 1, size do if items[i] == nil then parked = i; break end end
    if not parked then return fail("Lass mindestens einen freien Slot in der Crystal Chest.") end
    drive.stop()
    local ok, count = pcall(chest.pullItems, driveName, 1, 1, parked)
    if not ok or count ~= 1 then
      return fail("Auswurf fehlgeschlagen. Laufwerk und Kisten-Slot " .. parked ..
        " pruefen." .. (not ok and (" " .. tostring(count)) or ""))
    end
    if drive.isReady() then return fail("Laufwerk meldet weiterhin eine Kassette. Bitte Inventare pruefen.") end
    print("Alte Kassette zurueck in Slot " .. parked .. ".")
  elseif eject then
    print("Das Laufwerk ist schon leer.")
    return
  end
  if eject then return end
  local ok, count = pcall(chest.pushItems, driveName, slot, 1, 1)
  if not ok or count ~= 1 then
    local rolledBack = false
    -- Only roll back a confirmed no-op. On an exception, don't guess where the item is.
    if parked and ok and count == 0 and not drive.isReady() then
      local returned, moved = pcall(chest.pushItems, driveName, parked, 1, 1)
      rolledBack = returned and moved == 1 and drive.isReady()
    end
    return fail("Einlegen fehlgeschlagen." ..
      (rolledBack and " Alte Kassette wieder eingelegt." or " Kiste und Laufwerk pruefen.") ..
      (not ok and (" " .. tostring(count)) or ""))
  end
  if not drive.isReady() then return fail("Transfer gemeldet, aber das Laufwerk ist nicht bereit. Bitte nachsehen.") end
  drive.seek(-drive.getSize())
  if drive.play() == false then return fail("Kassette eingelegt, Wiedergabe nicht gestartet. Taste am Laufwerk pruefen.") end
  print("Spielt: " .. tapeName(drive))
end
local ok, message = pcall(main)
if not ok then
  if printError then printError(tostring(message)) else print(tostring(message)) end
end
