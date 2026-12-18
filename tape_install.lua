-- Computronics / Tekkit SMP 1.12.2. Schreibt nur nach ausdruecklicher Bestaetigung.
local args = {...}
local path = shell.resolve(args[1] or "time_to_suffer.dfpwm")
local drives = {peripheral.find("tape_drive")}
local tape
if args[2] then
  tape = peripheral.wrap(args[2])
else
  tape = drives[1]
end
if not args[2] and #drives > 1 then
  error("Mehrere Laufwerke: tape_install time_to_suffer.dfpwm LAUFWERKSNAME", 0)
end
if not tape or not tape.isReady or not tape.isReady() then
  error("Tape Drive mit eingelegter Kassette fehlt.", 0)
end
if not fs.exists(path) or fs.isDir(path) then
  error("Audio-Datei fehlt: " .. path, 0)
end
local size, capacity = fs.getSize(path), tape.getSize()
if size < 1 or size >= capacity then
  error("Die Datei passt nicht aufs Band. Nutze eine leere 4-Minuten-Kassette.", 0)
end
print("Das Band wird ab Anfang ueberschrieben.")
print("Nur mit einer leeren Kassette fortfahren.")
write("Zum Bestaetigen JA tippen: ")
if (read() or ""):upper() ~= "JA" then print("Abgebrochen."); return end
local input = assert(fs.open(path, "rb"))
local function chunk(n)
  local ok, r = pcall(input.read, n)
  if ok and (type(r) == "string" or r == nil) then return r end
  -- Auf aelteren CC-Builds liefert read() ein einzelnes Byte.
  local bytes = {}
  if ok and type(r) == "number" then bytes[1] = string.char(r) end
  for i = #bytes + 1, n do
    local b = input.read()
    if b == nil then break end
    bytes[i] = type(b) == "number" and string.char(b) or b
  end
  if #bytes > 0 then return table.concat(bytes) end
end
local ok, failure = pcall(function()
  tape.stop()
  tape.seek(-capacity)
  local written, first, last = 0, nil, nil
  while written < size do
    assert(tape.isReady(), "Kassette wurde entfernt.")
    local n = math.min(4096, size - written)
    local block = chunk(n)
    assert(block and #block == n, "Datei vorzeitig zu Ende.")
    first = first or block:sub(1, 16)
    last = block:sub(-16)
    tape.write(block)
    written = written + #block
    if written % 65536 == 0 then print(math.floor(written * 100 / size) .. "%") end
    sleep(0)
  end
  -- Eine kurze Stichprobe am Anfang und Ende checken, dann zurueckspulen.
  tape.seek(-capacity)
  assert(tape.read(#first) == first, "Bandpruefung am Anfang fehlgeschlagen.")
  tape.seek(size - #first - #last)
  assert(tape.read(#last) == last, "Bandpruefung am Ende fehlgeschlagen.")
  tape.seek(-capacity)
  tape.setLabel("Roekeloos - Time to Suffer")
  tape.setSpeed(1)
  tape.setVolume(0.35)
end)
input.close()
if not ok then error(failure, 0) end
print("Fertig. Starte mit: tape play")
