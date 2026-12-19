-- Tekkit SMP / CC:Tweaked 1.89 / Computronics.
-- Langvideo-Player fuer einen separaten Advanced Monitor und tape_drive_19.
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

local function integer(x, low, high)
    return type(x) == "number" and x % 1 == 0 and x >= low and x <= high
end

local function selectMonitor(name)
    if name then
        local device = peripheral.getType(name) == "monitor" and peripheral.wrap(name)
        if not device or not device.isColor() then fail("Kein Advanced Monitor: " .. name) end
        return device, name
    end
    local candidates = {}
    for _, n in ipairs(peripheral.getNames()) do
        if peripheral.getType(n) == "monitor" then
            local device = peripheral.wrap(n)
            if device and device.isColor() then candidates[#candidates+1] = n end
        end
    end
    table.sort(candidates)
    if #candidates == 0 then fail("Kein Advanced Monitor angeschlossen. Pruefe peripherals und das Wired Modem.") end
    if #candidates > 1 then
        print("Mehrere Advanced Monitors:")
        for _, n in ipairs(candidates) do print("  " .. n) end
        fail("Den Videomonitor als zweites Argument angeben: tape_video demo MONITORNAME")
    end
    return peripheral.wrap(candidates[1]), candidates[1]
end

local function main()
    if not args[1] then
        print("tape_video setup")
        print("tape_video demo [MONITORNAME] [hd|hd10|gross]")
        print('tape_video "https://youtu.be/VIDEO_ID" [MONITORNAME] [hd|hd10|gross]')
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
        print("Bridge verbunden. Dieselbe Verbindung gilt fuer tape_youtube.")
        return
    end

    local base, key = settings.get(BASE_SETTING), settings.get(KEY_SETTING)
    if type(base) ~= "string" or type(key) ~= "string" then fail("Zuerst tape_video setup ausfuehren.") end
    base = makeUrl(base)
    local name, sizeMode = args[2], args[3] or "normal"
    local accepted = {normal=true,gross=true,hd=true,hd10=true}
    if accepted[name] then sizeMode, name = name, nil end
    if not accepted[sizeMode] then fail("Bildmodus: normal, gross, hd oder hd10.") end
    local hq = sizeMode == "hd" or sizeMode == "hd10"
    local mon, monName = selectMonitor(name)
    if not mon.blit or not mon.getTextScale or not mon.getPaletteColor or not mon.setPaletteColor then
        fail("Dieser Monitor bietet die benoetigten Farb- und Zeichenfunktionen nicht.")
    end
    if peripheral.getType(DEFAULT_DRIVE) ~= "tape_drive" then fail("Tape Drive nicht gefunden: " .. DEFAULT_DRIVE) end
    local tape = peripheral.wrap(DEFAULT_DRIVE)
    if not tape or not tape.isReady() then fail("Leere Kassette in " .. DEFAULT_DRIVE .. " einlegen.") end
    local capacity = tape.getSize()
    local targetCols,targetRows
    if hq then
        local previous = mon.getTextScale()
        if previous ~= 0.5 then mon.setTextScale(0.5) end
        local w,h = mon.getSize()
        if previous ~= 0.5 then mon.setTextScale(previous) end
        local fit = math.min(math.floor(w/8),math.floor(h/3),20)
        if fit < 8 then fail("Wand fuer HD zu klein. Verwende gross oder normal.") end
        targetCols,targetRows=fit*8,fit*3
        print("HD-Pixel: " .. (targetCols*2) .. "x" .. (targetRows*3) .. " | " .. (sizeMode == "hd" and 20 or 10) .. " FPS Ziel")
    end
    local mode = args[1] == "demo" and "demo" or "video"
    local job = request(base, key, "/jobs", {mode=mode, size=sizeMode, cols=targetCols, rows=targetRows, url=mode == "video" and args[1] or nil}).job
    if type(job) ~= "string" or #job ~= 24 or not job:match("^[0-9a-f]+$") then fail("Ungueltiger Auftrag.") end
    local path = "/job/" .. job
    print("Windows-Bridge bereitet Bild und Ton vor ...")
    local state, lastStage
    for _ = 1, 1200 do
        state = request(base, key, path)
        if state.state ~= "working" then break end
        if type(state.message) == "string" and state.message ~= lastStage then
            print(state.message); lastStage = state.message
        end
        sleep(2)
    end
    if not state or state.state == "working" then fail("Umwandlung dauert zu lange; Windows-Fenster pruefen.") end
    if state.state == "error" then fail(state.message or "Umwandlung fehlgeschlagen.") end

    local limitCols, limitRows, expectFps = 32,12,6
    if sizeMode == "gross" then limitCols,limitRows=64,24 end
    if hq then limitCols,limitRows,expectFps=targetCols,targetRows,(sizeMode == "hd" and 20 or 10) end
    local prefix = hq and 48 or 0
    if state.state ~= "ready" or state.mode ~= "video" or state.rate ~= 48000 or state.fps ~= expectFps
        or state.cols ~= limitCols or state.rows ~= limitRows or not integer(state.frames, 1, 960*expectFps)
        or not integer(state.size, 1, 5760000) or not integer(state.video_part_frames, 1, 120)
        or not integer(state.audio_part_bytes, 8192, 400000)
        or (hq and state.palette_bytes ~= prefix)
        or (not hq and (type(state.palette) ~= "table" or #state.palette ~= 16)) then
        fail("Die Bridge liefert keine passenden Videodaten. Die neue tape_bridge.py starten.")
    end
    if not hq then
        for i=1,16 do if not integer(state.palette[i], 0, 16777215) then fail("Ungueltige Farbpalette.") end end
    end
    if state.size >= capacity then
        fail(string.format("Band zu klein: Clip %.1f Min., Band ca. %.1f Min. Groesseres Band einlegen.",
            state.size/360000, capacity/360000))
    end

    local cols, rows, fps = state.cols, state.rows, state.fps
    local rowSize, frameSize = cols * 3, cols * rows * 3
    local partFrames = state.video_part_frames
    local totalParts = math.ceil(state.frames / partFrames)
    local preloaded=math.min(hq and 5 or 2,totalParts)
    local buffer, audio = {}, {}
    local function fetchPart(part)
        local amount = math.min(partFrames, state.frames-(part-1)*partFrames)
        local data = request(base,key,path .. "/video/" .. part,nil,true)
        if #data ~= prefix + amount * frameSize then fail("Bildteil " .. part .. " unvollstaendig.") end
        if not hq then
            for line=0,amount * rows - 1 do
                local i = line * rowSize + 1
                if not data:sub(i + cols, i + rowSize - 1):match("^[0-9a-f]+$") then
                    fail("Ungueltige Videofarben in Bildteil " .. part .. ".")
                end
            end
        end
        return data
    end
    print("Puffere den Anfang und lade den ganzen Ton ...")
    for p=1,preloaded do buffer[p] = fetchPart(p) end
    for p=1,math.ceil(state.size/state.audio_part_bytes) do
        local data = request(base,key,path .. "/audio/" .. p,nil,true)
        local size = math.min(state.audio_part_bytes,state.size-(p-1)*state.audio_part_bytes)
        if #data ~= size then fail("Ton unvollstaendig. Die Kassette wurde nicht beschrieben.") end
        audio[p] = data
    end
    local sample = math.min(16,state.size)
    local firstAudio = audio[1]:sub(1,sample)
    local tail = audio[#audio]
    if #tail < sample and #audio > 1 then tail = audio[#audio-1]:sub(-sample) .. tail end
    local lastAudio = tail:sub(-sample)
    local title = tostring(state.title or "Tekkit Video"):gsub("[%z\1-\31\127-\255]", ""):sub(1,75)
    if title == "" then title = "Tekkit Video" end
    print("Clip: " .. title .. " (" .. math.ceil(state.frames / fps) .. " s)")
    print("Monitor: " .. monName .. " | Ton: " .. DEFAULT_DRIVE)
    print("Nur leere Kassette verwenden; Monitor wird fuer den Test geleert.")
    if ask("Schreiben und abspielen? JA tippen: "):upper() ~= "JA" then print("Abgebrochen. Nichts geschrieben."); return end
    if not tape.isReady() or tape.getSize() ~= capacity then fail("Die Kassette hat sich geaendert. Neu starten.") end

    local oldScale, oldBg, oldFg = mon.getTextScale(), mon.getBackgroundColor(), mon.getTextColor()
    local oldPalette = {}
    for i=0,15 do oldPalette[i] = {mon.getPaletteColor(2^i)} end
    local oldLabel = tape.getLabel()
    local expectedLabel = oldLabel
    local didWrite, playing, cleared = false, false, false
    local function sameTape()
        return tape.isReady() and tape.getSize() == capacity and tape.getLabel() == expectedLabel
    end
    local success, issue = pcall(function()
        local w,h
        for _, scale in ipairs(hq and {0.5} or {3,2.5,2,1.5,1,0.5}) do
            mon.setTextScale(scale)
            w,h = mon.getSize()
            if w >= cols and h >= rows then break end
        end
        if w < cols or h < rows then
            fail("Monitor zu klein: " .. w .. "x" .. h .. " Textfelder. Brauche mindestens " .. cols .. "x" .. rows .. ".")
        end
        local x,y = math.floor((w-cols)/2)+1, math.floor((h-rows)/2)+1
        local currentPart, bufferError, palettePart = 1, nil, nil
        local activePalette, savedRows = {}, {}
        local function applyColor(i,rgb)
            if activePalette[i] ~= rgb then
                mon.setPaletteColor(2^i,rgb)
                activePalette[i] = rgb
            end
        end
        local function draw(frame)
            local part = math.floor((frame - 1) / partFrames) + 1
            local pic = buffer[part]
            if not pic then fail(bufferError or ("Keine Videodaten fuer Abschnitt " .. part .. ". Tunnel pruefen.")) end
            if part > currentPart then
                for n=currentPart,part-1 do buffer[n] = nil end
                currentPart = part
            end
            if hq and part ~= palettePart then
                for n=0,15 do
                    local r,g,b=pic:byte(n*3+1,n*3+3)
                    applyColor(n,r*65536+g*256+b)
                end
                palettePart=part
            end
            local offset = prefix + ((frame - 1) % partFrames) * frameSize
            for r=0,rows-1 do
                local i = offset + r * rowSize + 1
                local line=pic:sub(i,i+rowSize-1)
                if line ~= savedRows[r] then
                    mon.setCursorPos(x,y+r)
                    mon.blit(line:sub(1,cols),line:sub(cols+1,cols*2),line:sub(cols*2+1))
                    savedRows[r]=line
                end
            end
        end
        print("Schreibe Ton auf die Kassette ...")
        tape.stop()
        tape.seek(-capacity)
        for j,data in ipairs(audio) do
            for pos=1,#data,4096 do
                if not sameTape() then fail("Kassette entfernt oder gewechselt.") end
                didWrite = true
                tape.write(data:sub(pos,pos+4095))
                sleep(0)
            end
            if #audio > 2 and (j == #audio or j % 3 == 0) then print(math.floor(100*j/#audio) .. "%") end
        end
        audio = nil
        if not sameTape() then fail("Kassette entfernt oder gewechselt.") end
        tape.seek(-capacity)
        if tape.read(sample) ~= firstAudio then fail("Bandpruefung am Anfang fehlgeschlagen.") end
        tape.seek(-capacity)
        tape.seek(state.size-sample)
        if tape.read(sample) ~= lastAudio then fail("Bandpruefung am Ende fehlgeschlagen.") end
        tape.seek(-capacity)
        tape.setSpeed(1)
        tape.setLabel(title)
        expectedLabel = title

        if not hq then for i=0,15 do applyColor(i,state.palette[i+1]) end end
        mon.setBackgroundColor(1) -- entry zero is black in this clip's palette
        mon.clear()
        cleared = true
        draw(1)
        print("Spielt. Strg+T gedrueckt halten zum Stoppen.")
        local function playback()
            playing = true
            tape.play()
            local start, last = os.clock(), 1
            local duration = math.max(state.frames / fps,state.size / 6000)
            while os.clock() - start < duration do
                if not sameTape() or (tape.getState and tape.getState() ~= "PLAYING") then break end
                local frame = math.min(state.frames,math.floor((os.clock()-start)*fps+0.000001)+1)
                if last ~= frame then draw(frame); last = frame end
                sleep(0.05)
            end
        end
        local function prefetch()
            for n=preloaded+1,totalParts do
                while n > currentPart + (hq and 5 or 2) do sleep(0.3) end
                for attempt=1,3 do
                    local ok, result = pcall(fetchPart,n)
                    if ok then buffer[n]=result; break end
                    if tostring(result):find("Terminated",1,true) then error(result,0) end
                    bufferError = "Video-Nachladen fehlgeschlagen: " .. tostring(result)
                    sleep(0.5)
                end
                if not buffer[n] then break end
            end
            while true do sleep(1) end
        end
        if totalParts > preloaded then parallel.waitForAny(playback,prefetch) else playback() end
    end)
    if playing or didWrite then
        pcall(function() if sameTape() then tape.stop(); tape.seek(-capacity) end end)
    end
    pcall(function()
        for i=0,15 do mon.setPaletteColor(2^i,table.unpack(oldPalette[i])) end
        mon.setTextScale(oldScale)
        mon.setBackgroundColor(oldBg)
        mon.setTextColor(oldFg)
        if cleared then mon.clear(); mon.setCursorPos(1,1) end
    end)
    if not success then
        if tostring(issue):find("Terminated",1,true) and playing then print("Wiedergabe gestoppt."); return end
        if didWrite and not playing then fail(tostring(issue) .. " Kassette kann teilweise beschrieben sein.") end
        fail(tostring(issue))
    end
    print("Clip beendet. Kassette zurueckgespult.")
end

local ok, err = pcall(main)
if not ok then printError(tostring(err)) end
