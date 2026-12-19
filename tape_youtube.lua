-- Tekkit SMP / CC:Tweaked 1.89 / Computronics.
-- Schreibt ausschliesslich auf das angegebene Laufwerk, nach JA.
local args = {...}
local DEFAULT_DRIVE = "tape_drive_19"
local BASE_SETTING = "tape_youtube.bridge"
local KEY_SETTING = "tape_youtube.key"

local function fail(message)
    error(message, 0)
end

local function ask(prompt, mask)
    write(prompt)
    return ((read(mask) or ""):match("^%s*(.-)%s*$"))
end

local function makeUrl(value)
    value = value:gsub("/+$", ""):lower()
    if not value:match("^https://[a-z0-9][a-z0-9%-]*%.trycloudflare%.com$") then
        fail("Die komplette https://...trycloudflare.com-Adresse ohne /ping.txt eingeben.")
    end
    return value
end

local function request(base, key, path, body, binary)
    local headers = {["X-Tape-Key"] = key, ["Accept-Encoding"] = "identity"}
    local h, err, failed
    local url = base .. path
    if body ~= nil then
        headers["Content-Type"] = "application/json"
        h, err, failed = http.post(url, (textutils.serializeJSON or textutils.serialiseJSON)(body), headers, false)
    else
        h, err, failed = http.get(url, headers, binary == true)
    end
    if not h then
        if failed then
            local code = failed.getResponseCode()
            local ok, raw = pcall(failed.readAll)
            failed.close()
            if ok and type(raw) == "string" and #raw < 2048 then
                local data = (textutils.unserializeJSON or textutils.unserialiseJSON)(raw)
                if type(data) == "table" and type(data.message) == "string" then
                    fail(data.message)
                end
            end
            fail("Bridge antwortet mit HTTP " .. tostring(code) .. ".")
        end
        fail("Bridge nicht erreichbar: " .. tostring(err))
    end
    local ok, data = pcall(h.readAll)
    h.close()
    if not ok or type(data) ~= "string" then fail("Unvollstaendige Antwort von der Bridge.") end
    if binary then return data end
    local result = (textutils.unserializeJSON or textutils.unserialiseJSON)(data)
    if type(result) ~= "table" then fail("Keine gueltige Antwort vom Tape-Konverter.") end
    return result
end

local function main()
    if not args[1] then
        print("tape_youtube setup")
        print('tape_youtube "https://youtu.be/VIDEO_ID" [Laufwerk]')
        return
    end
    if not http or not http.get or not http.post then fail("HTTP ist auf diesem Computer deaktiviert.") end

    if args[1] == "setup" then
        local base = makeUrl(ask("HTTPS-Tunneladresse: "))
        local key = ask("Bridge-Schluessel: ", "*")
        if #key ~= 32 or not key:match("^[0-9a-f]+$") then fail("Ungueltiger Bridge-Schluessel.") end
        if not request(base, key, "/auth").ok then fail("Verbindungspruefung fehlgeschlagen.") end
        settings.set(BASE_SETTING, base)
        settings.set(KEY_SETTING, key)
        if not settings.save() then fail("Einstellungen konnten nicht gespeichert werden.") end
        print("Bridge verbunden. Schluessel nicht weitergeben.")
        return
    end

    local base, key = settings.get(BASE_SETTING), settings.get(KEY_SETTING)
    if type(base) ~= "string" or type(key) ~= "string" then fail("Zuerst tape_youtube setup ausfuehren.") end
    base = makeUrl(base)
    local driveName = args[2] or DEFAULT_DRIVE
    if peripheral.getType(driveName) ~= "tape_drive" then fail("Tape Drive nicht gefunden: " .. driveName) end
    local tape = peripheral.wrap(driveName)
    if not tape or not tape.isReady() then fail("Leere Kassette in " .. driveName .. " einlegen.") end
    local capacity = tape.getSize()

    local job = request(base, key, "/jobs", {url = args[1]}).job
    if type(job) ~= "string" or #job ~= 24 or not job:match("^[0-9a-f]+$") then fail("Ungueltiger Auftrag.") end
    local path = "/job/" .. job
    print("Windows-PC laedt und wandelt die Tonspur um ...")
    local state
    for _ = 1, 105 do
        state = request(base, key, path)
        if state.state ~= "working" then break end
        sleep(2)
    end
    if not state or state.state == "working" then fail("Umwandlung dauert zu lange; Windows-Fenster pruefen.") end
    if state.state == "error" then fail(state.message or "Umwandlung fehlgeschlagen.") end
    local size = state.size
    if state.state ~= "ready" or state.rate ~= 48000 or type(size) ~= "number"
       or size % 1 ~= 0 or size < 1 or size > 5760000 then
        fail("Ungueltige Audiodaten. Die Kassette wurde nicht beschrieben.")
    end
    if size >= capacity then fail("Der Song passt nicht auf diese Kassette. Eine groessere einlegen und neu starten.") end

    print("Empfange die fertige Datei ...")
    local audio = request(base, key, path .. "/audio", nil, true)
    if #audio ~= size then fail("Download unvollstaendig. Die Kassette wurde nicht beschrieben.") end
    local name = tostring(state.title or "YouTube"):gsub("[%z\1-\31\127-\255]", ""):sub(1, 75)
    if name == "" then name = "YouTube" end
    print("Titel: " .. name)
    print("Laufwerk: " .. driveName)
    local seconds = math.floor(size / 6000)
    print(string.format("Laenge: %d:%02d", math.floor(seconds / 60), seconds % 60))
    print("Nur mit einer leeren Kassette fortfahren. Der Bandanfang wird ueberschrieben.")
    if ask("Zum Schreiben JA eingeben: "):upper() ~= "JA" then print("Abgebrochen. Nichts geschrieben."); return end
    if not tape.isReady() or tape.getSize() ~= capacity then fail("Die Kassette hat sich geaendert. Neu starten.") end

    local oldLabel = tape.getLabel()
    local function cassetteReady()
        return tape.isReady() and tape.getSize() == capacity and tape.getLabel() == oldLabel
    end
    local success, problem = pcall(function()
        tape.stop()
        tape.seek(-capacity)
        for pos = 1, size, 4096 do
            if not cassetteReady() then fail("Kassette entfernt oder gewechselt.") end
            tape.write(audio:sub(pos, pos + 4095))
            if pos % 65536 == 1 then
                print(math.floor(math.min(pos + 4095, size) * 100 / size) .. "%")
            end
            sleep(0)
        end
        if not cassetteReady() then fail("Kassette entfernt oder gewechselt.") end
        local probe = math.min(16, size)
        tape.seek(-capacity)
        if tape.read(probe) ~= audio:sub(1, probe) then fail("Bandpruefung am Anfang fehlgeschlagen.") end
        tape.seek(-capacity)
        tape.seek(size - probe)
        if tape.read(probe) ~= audio:sub(-probe) then fail("Bandpruefung am Ende fehlgeschlagen.") end
        tape.seek(-capacity)
        tape.setSpeed(1)
        tape.setLabel(name)
    end)
    if not success then
        pcall(function() if cassetteReady() then tape.stop(); tape.seek(-capacity) end end)
        fail(tostring(problem) .. " Die Kassette kann teilweise beschrieben sein.")
    end
    print("Fertig. Die Kassette ist zurueckgespult.")
    if ask("Jetzt auf " .. driveName .. " abspielen? [JA/Nein]: "):upper() == "JA" then
        tape.play()
    end
end

local ok, err = pcall(main)
if not ok then printError(tostring(err)) end
