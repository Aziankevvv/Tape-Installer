-- Tekkit SMP / CC:Tweaked 1.89 / Computronics.
-- Langvideo-Player fuer einen separaten Advanced Monitor und tape_drive_19.
local args = {...}
local DEFAULT_DRIVE = "tape_drive_19"
local BASE_SETTING = "tape_youtube.bridge"
local KEY_SETTING = "tape_youtube.key"
local VIDEO_RATE, BYTES_PER_SECOND, MAX_SECONDS = 96000, 12000, 60 * 60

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
        print("tape_video demo-playlist [MONITORNAME] [hd|hd10|gross]")
        print('tape_video playlist "PLAYLIST-LINK" [MONITORNAME] [hd|hd10|gross]')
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
    local playlist = args[1] == "playlist" or args[1] == "demo-playlist"
    local offset = args[1] == "playlist" and 1 or 0
    if offset == 1 and not args[2] then fail('tape_video playlist "PLAYLIST-LINK" hd') end
    local name, sizeMode = args[2+offset], args[3+offset] or "normal"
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
    local function submit(mode, url)
        local payload = mode == "playlist" and {mode=mode, url=url} or
            {mode=mode, size=sizeMode, cols=targetCols, rows=targetRows, url=url}
        local reply = request(base,key,"/jobs",payload)
        if type(reply.job) ~= "string" or #reply.job ~= 24 or not reply.job:match("^[0-9a-f]+$") then
            fail("Ungueltiger Auftrag.")
        end
        return reply
    end
    local function awaitJob(job)
        local state, lastStage
        for _ = 1, 5100 do
            state = request(base,key,"/job/"..job)
            if state.state ~= "working" then return state end
            if type(state.message) == "string" and state.message ~= lastStage then
                print(state.message); lastStage = state.message
            end
            sleep(2)
        end
        fail("Umwandlung dauert zu lange; Windows-Fenster pruefen.")
    end
    local queue = {}
    if args[1] == "playlist" then
        local state = awaitJob(submit("playlist",args[2]).job)
        if state.state ~= "ready" then fail(state.message or "Playlist konnte nicht gelesen werden.") end
        if state.mode ~= "playlist" or type(state.entries) ~= "table" or #state.entries < 1 or #state.entries > 100 then
            fail("Keine gueltige Playlist erhalten. Neue tape_bridge.py verwenden.")
        end
        for _,id in ipairs(state.entries) do
            if type(id) ~= "string" or #id ~= 11 or not id:match("^[a-zA-Z0-9_-]+$") then fail("Ungueltige Video-ID.") end
            queue[#queue+1] = {mode="video",url="https://youtu.be/"..id}
        end
    elseif args[1] == "demo-playlist" then
        queue = {{mode="demo"},{mode="demo"}}
    else
        local mode = args[1] == "demo" and "demo" or "video"
        queue[1] = {mode=mode,url=mode=="video" and args[1] or nil}
    end
    local confirmedLabel = tape.getLabel()
    local sessionTag = playlist and (" [P"..tostring(os.epoch and os.epoch("utc") or os.clock()).."]") or ""
    if playlist then
        print(#queue .. " Videos. Die ganze Playlist ueberschreibt dieselbe Kassette bei jedem Clip.")
        if ask("Nur mit entbehrlicher Kassette. Zum Start JA tippen: "):upper() ~= "JA" then
            print("Abgebrochen. Nichts geschrieben."); return
        end
    end
    local completed = 0

    local function playClip(submission, nextEntry)
        local path = "/job/" .. submission.job
        print(submission.cached and "Video aus dem Windows-Cache." or "Windows-Bridge bereitet Bild und Ton vor ...")
        local state = awaitJob(submission.job)
        if state.state == "error" then
            if not playlist then fail(state.message or "Umwandlung fehlgeschlagen.") end
            print("Clip uebersprungen: " .. (state.message or "Umwandlung fehlgeschlagen."))
            return "skip"
        end

        local limitCols, limitRows, expectFps = 32,12,6
        if sizeMode == "gross" then limitCols,limitRows=64,24 end
        if hq then limitCols,limitRows,expectFps=targetCols,targetRows,(sizeMode == "hd" and 20 or 10) end
        local prefix = 48
        if state.state ~= "ready" or state.mode ~= "video" or state.rate ~= VIDEO_RATE or state.fps ~= expectFps
            or state.cols ~= limitCols or state.rows ~= limitRows or not integer(state.frames, 1, MAX_SECONDS*expectFps)
            or not integer(state.size, 1, MAX_SECONDS*BYTES_PER_SECOND) or not integer(state.video_part_frames, 1, 120)
            or not integer(state.audio_part_bytes, 8192, 400000)
            or state.palette_bytes ~= prefix then
            fail("Die Bridge liefert keine passenden Videodaten. Die neue 96-kHz-tape_bridge.py starten.")
        end
        if state.size > capacity or capacity <= 1 then
            fail(string.format("Band zu klein: Clip %.1f Min., Band ca. %.1f Min. Groesseres Band einlegen.",
                state.size/(60*BYTES_PER_SECOND), capacity/(60*BYTES_PER_SECOND)))
        end

        -- Computronics writes/reads byte arrays only up to the penultimate byte.
        local writeSize = math.min(state.size, capacity - 1)

        local cols, rows, fps = state.cols, state.rows, state.fps
        local rowSize, frameSize = cols * 3, cols * rows * 3
        local partFrames = state.video_part_frames
        local totalParts = math.ceil(state.frames / partFrames)
        local preloaded=math.min(hq and 5 or 2,totalParts)
        local buffer = {}
        local function fetchPart(part)
            local amount = math.min(partFrames, state.frames-(part-1)*partFrames)
            local data = request(base,key,path .. "/video/" .. part,nil,true)
            if #data ~= prefix + amount * frameSize then fail("Bildteil " .. part .. " unvollstaendig.") end
            if not hq then
                for line=0,amount * rows - 1 do
                    local i = prefix + line * rowSize + 1
                    if not data:sub(i + cols, i + rowSize - 1):match("^[0-9a-f]+$") then
                        fail("Ungueltige Videofarben in Bildteil " .. part .. ".")
                    end
                end
            end
            return data
        end
        local function getAudio(p)
            local expected = math.min(state.audio_part_bytes,state.size-(p-1)*state.audio_part_bytes)
            local lastError
            for attempt=1,3 do
                local ok,data=pcall(request,base,key,path .. "/audio/" .. p,nil,true)
                if ok and #data == expected then
                    return data:sub(1,math.min(expected,writeSize-(p-1)*state.audio_part_bytes))
                end
                if not ok and tostring(data):find("Terminated",1,true) then error(data,0) end
                lastError = ok and "Laenge stimmt nicht" or tostring(data)
                if attempt < 3 then sleep(0.5) end
            end
            fail("Tonabschnitt " .. p .. " konnte nicht geladen werden: " .. lastError)
        end
        print("Puffere den Videoanfang und pruefe den ersten Tonabschnitt ...")
        for p=1,preloaded do buffer[p] = fetchPart(p) end
        local firstAudioPart = getAudio(1)
        local sample = math.min(16,writeSize)
        local firstAudio = firstAudioPart:sub(1,sample)
        local lastAudio = ""
        local audioParts = math.ceil(writeSize/state.audio_part_bytes)
        local title = tostring(state.title or "Tekkit Video"):gsub("[%z\1-\31\127-\255]", ""):sub(1,75)
        if title == "" then title = "Tekkit Video" end
        local seconds=math.ceil(state.frames/fps)
        print(string.format("Clip: %s (%d:%02d, 96 kHz)",title,math.floor(seconds/60),seconds%60))
        print("Monitor: " .. monName .. " | Ton: " .. DEFAULT_DRIVE)
        print("Nur leere Kassette verwenden. Band waehrend des Schreibens nicht wechseln.")
        if not playlist and ask("Schreiben und abspielen? JA tippen: "):upper() ~= "JA" then
            print("Abgebrochen. Nichts geschrieben."); return "stop"
        end
        if not tape.isReady() or tape.getSize() ~= capacity or tape.getLabel() ~= confirmedLabel then
            fail("Die Kassette hat sich geaendert. Neu starten.")
        end

        local oldScale, oldBg, oldFg = mon.getTextScale(), mon.getBackgroundColor(), mon.getTextColor()
        local oldPalette = {}
        for i=0,15 do oldPalette[i] = {mon.getPaletteColor(2^i)} end
        local oldLabel = tape.getLabel()
        local expectedLabel = oldLabel
        local didWrite, playing, cleared, changedSpeed, finished = false, false, false, false, false
        local nextJob
        local previousSpeed=1
        if tape.getSpeed then
            local ok,s=pcall(tape.getSpeed)
            if ok and type(s)=="number" and s>=0.25 and s<=2 then previousSpeed=s end
        end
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
                if part ~= palettePart then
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
            print("Schreibe 96-kHz-Ton abschnittsweise auf die Kassette ...")
            tape.stop()
            tape.seek(-capacity)
            expectedLabel = "[96k unvollstaendig]" .. sessionTag
            tape.setLabel(expectedLabel)
            for j=1,audioParts do
                local data=j==1 and firstAudioPart or getAudio(j)
                firstAudioPart=nil
                lastAudio=(lastAudio .. data:sub(-sample)):sub(-sample)
                for pos=1,#data,16384 do
                    if not sameTape() then fail("Kassette entfernt oder gewechselt.") end
                    didWrite=true
                    tape.write(data:sub(pos,pos+16383))
                    sleep(0)
                end
                if audioParts > 2 and (j == audioParts or j % 3 == 0) then
                    print(math.floor(100*j/audioParts) .. "% Ton geschrieben")
                end
            end
            if not sameTape() then fail("Kassette entfernt oder gewechselt.") end
            tape.seek(-capacity)
            if tape.read(sample) ~= firstAudio then fail("Bandpruefung am Anfang fehlgeschlagen.") end
            tape.seek(-capacity)
            tape.seek(writeSize-sample)
            if tape.read(sample) ~= lastAudio then fail("Bandpruefung am Ende fehlgeschlagen.") end
            tape.seek(-capacity)
            expectedLabel=("[96k] " .. title):sub(1,75-#sessionTag)..sessionTag
            tape.setLabel(expectedLabel)
            confirmedLabel = expectedLabel

            mon.setBackgroundColor(1) -- entry zero is black in this clip's palette
            mon.clear()
            cleared = true
            draw(1)
            print("Spielt. Strg+T gedrueckt halten zum Stoppen.")
            local function playback()
                tape.setSpeed(VIDEO_RATE/48000)
                changedSpeed=true
                playing = true
                tape.play()
                local start, last = os.clock(), 1
                local duration = math.max(state.frames / fps,state.size / BYTES_PER_SECOND)
                while os.clock() - start < duration do
                    if not sameTape() then return end
                    if tape.getState and tape.getState() ~= "PLAYING" then
                        finished = os.clock()-start >= duration-0.1
                        return
                    end
                    local frame = math.min(state.frames,math.floor((os.clock()-start)*fps+0.000001)+1)
                    if last ~= frame then draw(frame); last = frame end
                    sleep(0.05)
                end
                finished = true
            end
            local function prefetch()
                for n=preloaded+1,totalParts do
                    while n > currentPart + (hq and 5 or 2) do sleep(0.3) end
                    for attempt=1,3 do
                        local ok, result = pcall(fetchPart,n)
                        if ok then buffer[n]=result; bufferError=nil; break end
                        if tostring(result):find("Terminated",1,true) then error(result,0) end
                        bufferError = "Video-Nachladen fehlgeschlagen: " .. tostring(result)
                        sleep(0.5)
                    end
                    if not buffer[n] then break end
                end
                while true do sleep(1) end
            end
            local function stageNext()
                local ok, result = pcall(submit,nextEntry.mode,nextEntry.url)
                if ok then
                    nextJob = result
                    print("Naechsten Clip auf Windows gestartet.")
                elseif tostring(result):find("Terminated",1,true) then
                    error(result,0)
                end
                while true do sleep(1) end
            end
            if nextEntry and totalParts > preloaded then parallel.waitForAny(playback,prefetch,stageNext)
            elseif nextEntry then parallel.waitForAny(playback,stageNext)
            elseif totalParts > preloaded then parallel.waitForAny(playback,prefetch)
            else playback() end
        end)
        if playing or didWrite then
            pcall(function() if sameTape() then tape.stop(); tape.seek(-capacity) end end)
        end
        if changedSpeed then pcall(tape.setSpeed,previousSpeed) end
        pcall(function()
            for i=0,15 do mon.setPaletteColor(2^i,table.unpack(oldPalette[i])) end
            mon.setTextScale(oldScale)
            mon.setBackgroundColor(oldBg)
            mon.setTextColor(oldFg)
            if cleared then mon.clear(); mon.setCursorPos(1,1) end
        end)
        if not success then
            if tostring(issue):find("Terminated",1,true) and playing then print("Wiedergabe gestoppt."); return "stop" end
            if didWrite and not playing then fail(tostring(issue) .. " Kassette kann teilweise beschrieben sein.") end
            fail(tostring(issue))
        end
        if not finished then print("Wiedergabe gestoppt."); return "stop" end
        print("Clip beendet. Kassette zurueckgespult.")
        return "done",nextJob
    end

    local nextJob
    for i,entry in ipairs(queue) do
        if playlist then print(string.format("Playlist: %d / %d",i,#queue)) end
        local result
        result,nextJob = playClip(nextJob or submit(entry.mode,entry.url),queue[i+1])
        if result == "stop" then return end
        if result == "done" then completed = completed+1 end
    end
    if playlist then print(string.format("Playlist beendet: %d von %d abgespielt.",completed,#queue)) end
end

local ok, err = pcall(main)
if not ok then printError(tostring(err)) end
