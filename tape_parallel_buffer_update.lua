-- In-place updater for Tape Video Wall. No bridge address/key or settings are changed.
local args={...}
local path=args[1]
if not path then
    for _,candidate in ipairs({"tape_video.lua","tape_video","tape_video_wall.lua","tape_video_wall"}) do
        if fs.exists(candidate) and not fs.isDir(candidate) then path=candidate; break end
    end
end
if not path or not fs.exists(path) or fs.isDir(path) then
    error("Tape Video Wall nicht gefunden. Zuerst installieren.",0)
end
local file=assert(fs.open(path,"r"))
local old=file.readAll()
file.close()
if old:find("TAPE_PARALLEL_BUFFER_V2",1,true) then print("Parallelpuffer bereits installiert."); return end
local updated=old:gsub("\r\n","\n")
local function replaceExact(oldText,newText)
    local first,last=updated:find(oldText,1,true)
    if not first or updated:find(oldText,last+1,true) then
        error("Unbekannte Tape-Video-Version. Datei wurde nicht geaendert.",0)
    end
    updated=updated:sub(1,first-1)..newText..updated:sub(last+1)
end
if not updated:find("TAPE_FRAME_SKIP_V1",1,true) then
replaceExact([==[
            local currentPart, bufferError, palettePart = 1, nil, nil
]==],[==[
            -- TAPE_FRAME_SKIP_V1: the audio playback clock never waits for video.
            local currentPart, palettePart = 1, nil
            local stalledSince, skippedFrames = nil, 0
]==])
replaceExact([==[
                local pic = buffer[part]
                if not pic then fail(bufferError or ("Keine Videodaten fuer Abschnitt " .. part .. ". Tunnel pruefen.")) end
                if part > currentPart then
                    for n=currentPart,part-1 do buffer[n] = nil end
                    currentPart = part
                end
]==],[==[
                -- Advance even if this part has not arrived, so the downloader
                -- can abandon expired parts instead of chasing old frames.
                if part > currentPart then
                    for n=currentPart,part-1 do buffer[n] = nil end
                    currentPart = part
                end
                local pic = buffer[part]
                if not pic then
                    if not stalledSince then
                        stalledSince=frame
                        print("Bildpuffer kurz leer. Ton laeuft weiter.")
                    end
                    return false
                end
                if stalledSince then
                    skippedFrames=skippedFrames+math.max(0,frame-stalledSince)
                    stalledSince=nil
                    print("Bild wieder synchron.")
                end
]==])
replaceExact([==[
                        savedRows[r]=line
                    end
                end
            end
            if remoteSession then remoteSession.phase,remoteSession.audio="writing",0 end
]==],[==[
                        savedRows[r]=line
                    end
                end
                return true
            end
            if remoteSession then remoteSession.phase,remoteSession.audio="writing",0 end
]==])
replaceExact([==[
                    if last ~= frame then draw(frame); last = frame end
                    sleep(0.05)
                end
                finished = true
            end
            local function prefetch()
                for n=preloaded+1,totalParts do
                    while n > currentPart + lookahead do sleep(0.15) end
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
]==],[==[
                    if last ~= frame and draw(frame) then last = frame end
                    sleep(0.05)
                end
                if stalledSince then
                    skippedFrames=skippedFrames+math.max(0,state.frames-stalledSince+1)
                end
                if skippedFrames>0 then print("Verspaetete Videoframes uebersprungen: "..skippedFrames) end
                finished = true
            end
            local function prefetch()
                local n=preloaded+1
                while n<=totalParts do
                    n=math.max(n,currentPart)
                    while n>currentPart+lookahead do
                        sleep(0.1)
                        n=math.max(n,currentPart)
                    end
                    for attempt=1,3 do
                        if n<currentPart then break end
                        local ok, result = pcall(fetchPart,n)
                        if ok then
                            if n>=currentPart then buffer[n]=result end
                            break
                        end
                        if tostring(result):find("Terminated",1,true) then error(result,0) end
                        if n<currentPart then break end
                        if attempt<3 then sleep(0.25) end
                    end
                    -- Never stop the whole downloader because one part failed.
                    -- Skip past elapsed parts and keep prefetching newer ones.
                    n=math.max(n+1,currentPart)
                end
                while true do sleep(1) end
            end
]==])

end
replaceExact([==[
        local lookahead=wallFps and 5 or (hq and 5 or 2)
        local preloaded=math.min(lookahead,totalParts)
        local buffer = {}
]==],[==[
        -- TAPE_PARALLEL_BUFFER_V2: bounded queue of independently fetched future parts.
        local readers=(wallFps==20) and 4 or 1
        local lookahead=wallFps and 5 or (hq and 5 or 2)
        if readers>1 then
            local partBytes=prefix+partFrames*frameSize
            lookahead=math.max(5,math.min(12,math.floor((8*1024*1024)/partBytes)))
        end
        local preloaded=math.min(lookahead,totalParts)
        local buffer = {}
        local inFlight, retryAfter = {}, {}
]==])
replaceExact([==[
        for p=1,preloaded do buffer[p] = fetchPart(p) end
        local cachedPart, partData = 1,getAudio(1)
]==],[==[
        -- Parallel initial fill also avoids waiting for each HTTPS round trip.
        local nextInitial, initialFailed=1,false
        local function fillInitial()
            while nextInitial<=preloaded do
                local n=nextInitial
                nextInitial=nextInitial+1
                local lastError
                for attempt=1,3 do
                    local ok,data=pcall(fetchPart,n)
                    if ok then buffer[n]=data; break end
                    if tostring(data):find("Terminated",1,true) then error(data,0) end
                    lastError=tostring(data)
                    if attempt<3 then sleep(0.25) end
                end
                if not buffer[n] then
                    if n==1 then fail("Videoanfang nicht verfuegbar: "..lastError) end
                    initialFailed=true
                end
            end
        end
        if readers>1 then
            local loaders={}
            for i=1,math.min(readers,preloaded) do loaders[i]=fillInitial end
            parallel.waitForAll(table.unpack(loaders))
        else fillInitial() end
        local cachedPart, partData = 1,getAudio(1)
]==])
replaceExact([==[
                    for n=currentPart,part-1 do buffer[n] = nil end
]==],[==[
                    for n=currentPart,part-1 do
                        buffer[n]=nil
                        retryAfter[n]=nil
                    end
]==])
replaceExact([==[
            local function prefetch()
                local n=preloaded+1
                while n<=totalParts do
                    n=math.max(n,currentPart)
                    while n>currentPart+lookahead do
                        sleep(0.1)
                        n=math.max(n,currentPart)
                    end
                    for attempt=1,3 do
                        if n<currentPart then break end
                        local ok, result = pcall(fetchPart,n)
                        if ok then
                            if n>=currentPart then buffer[n]=result end
                            break
                        end
                        if tostring(result):find("Terminated",1,true) then error(result,0) end
                        if n<currentPart then break end
                        if attempt<3 then sleep(0.25) end
                    end
                    -- Never stop the whole downloader because one part failed.
                    -- Skip past elapsed parts and keep prefetching newer ones.
                    n=math.max(n+1,currentPart)
                end
                while true do sleep(1) end
            end
]==],[==[
            local function prefetch()
                while not finished do
                    local limit=math.min(totalParts,currentPart+lookahead)
                    local function available(n)
                        return not buffer[n] and not inFlight[n] and (retryAfter[n] or 0)<=os.clock()
                    end
                    local n
                    -- On underrun, prioritize upcoming parts. Other readers can
                    -- still recover the current part if the future is covered.
                    local first=stalledSince and currentPart+1 or currentPart
                    for candidate=first,limit do
                        if available(candidate) then n=candidate; break end
                    end
                    if not n and currentPart<=limit and available(currentPart) then n=currentPart end
                    if not n then
                        sleep(0.1)
                    else
                        -- Reserve before yielding to HTTP: never duplicate URL requests.
                        inFlight[n]=true
                        local ok,result=pcall(fetchPart,n)
                        inFlight[n]=nil
                        if not ok and tostring(result):find("Terminated",1,true) then error(result,0) end
                        if n>=currentPart then
                            if ok then
                                buffer[n]=result
                                retryAfter[n]=nil
                            else
                                -- A slow/broken chunk cannot block subsequent chunks.
                                retryAfter[n]=os.clock()+0.5
                            end
                        end
                    end
                end
                while true do sleep(1) end
            end
]==])
replaceExact([==[
            if nextEntry and totalParts > preloaded then parallel.waitForAny(playback,prefetch,stageNext)
            elseif nextEntry then parallel.waitForAny(playback,stageNext)
            elseif totalParts > preloaded then parallel.waitForAny(playback,prefetch)
            else playback() end
]==],[==[
            local tasks={playback}
            if totalParts>preloaded or initialFailed then
                for i=1,readers do tasks[#tasks+1]=prefetch end
            end
            if nextEntry then tasks[#tasks+1]=stageNext end
            if #tasks>1 then parallel.waitForAny(table.unpack(tasks)) else playback() end
]==])

local fn,err=load(updated,"@"..path,"t",{})
if not fn then error("Syntaxpruefung fehlgeschlagen: "..tostring(err),0) end
local tmp=path..".parallel_buffer_tmp"
if fs.exists(tmp) then error("Temporare Datei existiert bereits: "..tmp,0) end
local backup=path..".parallel_buffer_backup"
local suffix=1
while fs.exists(backup) do
    backup=path..".parallel_buffer_backup."..suffix
    suffix=suffix+1
end
local free=fs.getFreeSpace("/")
if free~="unlimited" and free<#updated+1024 then error("Nicht genug freier Speicher fuer das sichere Update.",0) end
local out=assert(fs.open(tmp,"w"))
out.write(updated)
out.close()
local verify=assert(fs.open(tmp,"r"))
local complete=verify.readAll()
verify.close()
if complete~=updated then fs.delete(tmp); error("Update konnte nicht vollstaendig gespeichert werden.",0) end
fs.move(path,backup)
local ok,moveError=pcall(fs.move,tmp,path)
if not ok then
    fs.move(backup,path)
    error("Update konnte nicht installiert werden: "..tostring(moveError),0)
end
print("20-FPS Parallelpuffer installiert.")
print("Sicherung: "..backup)
print("4 parallele Downloads; Ton laeuft ohne Unterbrechung weiter.")
