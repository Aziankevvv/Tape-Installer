-- Tekkit SMP / CC:Tweaked 1.89 / Computronics.
-- Langvideo-Player fuer einen separaten Advanced Monitor und tape_drive_19.
local cli = {...}
local DEFAULT_DRIVE = "tape_drive_19"
local BASE_SETTING = "tape_youtube.bridge"
local KEY_SETTING = "tape_youtube.key"
local VIDEO_RATE, MAX_SECONDS = 96000, 60 * 60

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

local WALL_COLS, WALL_ROWS, WALL_W, WALL_H, WALL_SCALE = 8, 6, 32, 16, 2.5
local WALL_SETTING = "tape_video.wall48"
local WALL_FPS = { wall=5, wall10=10, wall20=20 }

local function getPanel(name)
    if type(name) ~= "string" or peripheral.getType(name) ~= "monitor" then
        return nil
    end
    local mon = peripheral.wrap(name)
    if mon and mon.isColor() and mon.blit and mon.getTextScale and
        mon.getPaletteColor and mon.setPaletteColor then return mon end
end

local function positionPanel(m)
    m.setTextScale(WALL_SCALE)
    local w,h = m.getSize()
    if w < WALL_W or h < WALL_H then fail("Teilflaeche zu klein. Erwartet: 8 Bloecke breit, 6 hoch.") end
    return math.floor((w-WALL_W)/2),math.floor((h-WALL_H)/2),w==WALL_W+1
end

local function labelPanel(m, n)
    local scale = m.getTextScale()
    local ok, err = pcall(positionPanel,m)
    if not ok then m.setTextScale(scale); return false,err end
    local w,h = m.getSize()
    local label = "#" .. n
    m.setBackgroundColor(32768)
    m.setTextColor(16)
    m.clear()
    m.setCursorPos(math.floor((w-#label)/2)+1, math.floor(h/2)+1)
    m.write(label)
    return true
end

local function loadWall()
    local names = settings.get(WALL_SETTING)
    if type(names) ~= "table" or #names ~= WALL_COLS*WALL_ROWS then
        fail("Zuerst tape_video wallsetup ausfuehren.")
    end
    local tiles, used = {}, {}
    for i, name in ipairs(names) do
        local m = not used[name] and getPanel(name)
        if not m then fail("Flaeche #" .. i .. " fehlt oder ist doppelt. Verkabelung pruefen / wallsetup wiederholen.") end
        tiles[i],used[name] = m,true
    end
    return tiles
end

local function setupWall()
    print("Von VORNE: oben links anfangen und nach rechts bis #8.")
    print("Danach naechste Reihe wieder LINKS anfangen, bis #48 unten rechts.")
    print("Bereits angeklickte Monitore werden ignoriert. Strg+T bricht ab.")
    local names, used = {}, {}
    for i=1,WALL_COLS*WALL_ROWS do
        print(string.format("Klicke #%d  (Reihe %d, Spalte %d)",
            i,math.floor((i-1)/WALL_COLS)+1,(i-1)%WALL_COLS+1))
        while true do
            local _,name = os.pullEvent("monitor_touch")
            local m = not used[name] and getPanel(name)
            if m then
                local ok, detail = labelPanel(m,i)
                if ok then
                    names[i],used[name] = name,true
                    print("#"..i.." = "..name)
                    break
                else
                    print("#"..i.." nicht uebernommen: "..tostring(detail))
                end
            else
                print("Schon zugeordnet oder kein Advanced Monitor: "..tostring(name))
            end
        end
    end
    settings.set(WALL_SETTING,names)
    if not settings.save() then fail("Konnte die Monitorreihenfolge nicht speichern.") end
    print("48 Monitore gespeichert. tape_video walltest zeigt die Reihenfolge erneut.")
end

local function wallMonitor(tiles)
    local wall = {}
    local offsets, rendered = {}, {}
    local vx, vy = 1,1
    function wall.snapshot()
        local states = {}
        for i,m in ipairs(tiles) do
            local p = {}
            for c=0,15 do p[c] = {m.getPaletteColor(2^c)} end
            states[i] = {m.getTextScale(),m.getBackgroundColor(),m.getTextColor(),p}
        end
        return states
    end
    function wall.restore(states,cleared)
        for i,m in ipairs(tiles) do
            pcall(function()
                local s=states[i]
                for c=0,15 do m.setPaletteColor(2^c,table.unpack(s[4][c])) end
                m.setTextScale(s[1]); m.setBackgroundColor(s[2]); m.setTextColor(s[3])
                if cleared then m.clear(); m.setCursorPos(1,1) end
            end)
        end
    end
    function wall.init()
        for i,m in ipairs(tiles) do offsets[i]={positionPanel(m)} end
    end
    function wall.getSize() return WALL_COLS*WALL_W,WALL_ROWS*WALL_H end
    function wall.setPaletteColor(...) for _,m in ipairs(tiles) do m.setPaletteColor(...) end end
    function wall.setBackgroundColor(c) for _,m in ipairs(tiles) do m.setBackgroundColor(c) end end
    function wall.clear() for _,m in ipairs(tiles) do m.clear() end; rendered={} end
    function wall.setCursorPos(x,y) vx,vy=x,y end
    function wall.blit(t,f,b)
        local tileRow = math.floor((vy-1)/WALL_H)
        local y=(vy-1)%WALL_H+1
        local start, finish=vx,vx+#t-1
        for col=math.floor((start-1)/WALL_W),math.floor((finish-1)/WALL_W) do
            local i=tileRow*WALL_COLS+col+1
            local left=math.max(start,col*WALL_W+1)
            local right=math.min(finish,(col+1)*WALL_W)
            local a,z=left-start+1,right-start+1
            local tt,ff,bb=t:sub(a,z),f:sub(a,z),b:sub(a,z)
            local at=left-col*WALL_W
            local o=offsets[i]
            -- Stock 8x6 panels have one extra physical text column.
            -- Repeat the final character and its two colors locally:
            -- the 512x288 bridge format and panel boundaries stay intact.
            if o[3] and right==(col+1)*WALL_W then
                tt,ff,bb=tt..tt:sub(-1),ff..ff:sub(-1),bb..bb:sub(-1)
            end
            local key=i*WALL_H+y
            local prev=rendered[key]
            if not prev or prev[1]~=at or prev[2]~=tt or prev[3]~=ff or prev[4]~=bb then
                local m=tiles[i]
                m.setCursorPos(at+o[1],y+o[2]); m.blit(tt,ff,bb)
                rendered[key]={at,tt,ff,bb}
            end
        end
    end
    return wall
end

local function wallFillTest()
    local mon=wallMonitor(loadWall())
    local old=mon.snapshot()
    local ok,err=pcall(function()
        mon.init()
        mon.setBackgroundColor(colors.black)
        mon.clear()
        local w,h=mon.getSize()
        local t=string.rep(" ",w)
        local f=string.rep("0",w)
        local bands={string.rep("3",w),string.rep("5",w),string.rep("9",w)}
        for y=1,h do
            mon.setCursorPos(1,y)
            mon.blit(t,f,bands[math.floor((y-1)*3/h)+1])
        end
    end)
    if not ok then mon.restore(old,true); error(err,0) end
    print("Randtest: Farbflaechen bis zum Rahmen; keine Bridge und keine Kassette benutzt.")
end

local REMOTE_PROTOCOL = "videowand.control.v1"
local REMOTE_ACK = REMOTE_PROTOCOL .. ".ack"
local REMOTE_HOST_SETTING = "tape_video.remoteHost"
local remoteSession

local function remoteId(v)
    local n=tonumber(v)
    return integer(n,0,2147483647) and n ~= os.getComputerID() and n or nil
end

local function remoteConnection()
    local base,key = settings.get(BASE_SETTING),settings.get(KEY_SETTING)
    if type(base) ~= "string" or type(key) ~= "string" then fail("Zuerst tape_video setup ausfuehren.") end
    return makeUrl(base),key
end

local function isTicket(t)
    return type(t)=="string" and #t==32 and t:match("^[0-9a-f]+$")
end

local function radio(fn)
    if peripheral.getType("left") ~= "modem" or not peripheral.call("left","isWireless") then
        fail("Links muss ein Ender Modem angeschlossen sein.")
    end
    local alreadyOpen=rednet.isOpen("left")
    if not alreadyOpen then rednet.open("left") end
    local ok, err=pcall(fn)
    if not alreadyOpen then pcall(rednet.close,"left") end
    if not ok then error(err,0) end
    return err
end

local function configureRemote(v)
    local n=remoteId(v)
    if not n then fail("Befehl auf B: tape_video remoteconfig ID-VON-A") end
    settings.set(REMOTE_HOST_SETTING,n)
    if not settings.save() then fail("Host-ID konnte nicht gespeichert werden.") end
    print("Host A gespeichert: "..n)
end

local function readLive(base,key,host)
    return request(base,key,"/control/status/read",{host=host,client=os.getComputerID()})
end

local function timeLabel(n)
    n=math.floor(tonumber(n) or 0)
    return string.format("%d:%02d",math.floor(n/60),n%60)
end

local function conversionPercent(job)
    if type(job.percent)=="number" and job.percent>=0 and job.percent<=100 then
        return " ("..math.floor(job.percent).." %)"
    end
    return ""
end

local function showLive(s)
    if not s.online then print("Host A ist offline oder hat noch keinen Status gemeldet."); return end
    local phases={arming="Kassette freigeben (JA auf A)",idle="Wartet",prepare="Bereitet Video vor",
        confirm="Wartet auf JA von B",writing="Schreibt Kassette",playing="Spielt ab"}
    print("A: "..(phases[s.phase] or "?"))
    if s.clip and s.total and s.total>1 then print("Playlist: "..s.clip.." / "..s.total) end
    if s.title then print(s.title) end
    if s.windows then
        if type(s.windows.seconds)=="number" then
            print("Bild verarbeitet: "..s.windows.seconds.." Videosekunden"..conversionPercent(s.windows))
        elseif s.windows.state=="working" and s.windows.message then print(s.windows.message) end
    end
    if s.phase=="writing" then print("Ton auf Kassette: "..(s.audio or 0).."%") end
    if s.phase=="playing" then print(timeLabel(s.position).." / "..timeLabel(s.duration)) end
    if s.next_windows then
        if s.next_windows.state=="ready" then print("Naechster Clip ist vorbereitet.")
        elseif s.next_windows.state=="working" and s.next_windows.seconds then
            print("Naechster Clip: "..s.next_windows.seconds.." Videosekunden"..conversionPercent(s.next_windows))
        elseif s.next_windows.state=="working" then print("Naechster Clip wird vorbereitet.") end
    end
    if s.note then print(s.note) end
end

local runClient
runClient = function(kind,url,mode,approval,quiet)
    local host=remoteId(settings.get(REMOTE_HOST_SETTING))
    if not host then fail("Auf B zuerst: tape_video remoteconfig ID-VON-A") end
    local base,key=remoteConnection()
    if kind=="status" then
        local state=readLive(base,key,host); showLive(state)
        if state.phase=="confirm" then print("Auf B zum Bestaetigen: tape_video remote ja") end
        return
    elseif kind=="live" then
        local prompted
        while true do
            local state=readLive(base,key,host)
            term.clear(); term.setCursorPos(1,1)
            showLive(state)
            print("Strg+T schliesst nur diese Anzeige.")
            if state.phase=="confirm" and isTicket(state.approval) and prompted~=state.approval then
                prompted=state.approval
                local answer=ask("Ton auf freigegebene Kassetten schreiben? JA tippen: "):upper()
                if answer=="JA" then
                    local ok,err=pcall(runClient,"ja",nil,nil,state.approval)
                    if not ok then
                        if tostring(err):find("Terminated",1,true) then error(err,0) end
                        printError(tostring(err)); prompted=nil
                    end
                else
                    print("Nicht bestaetigt. A wartet noch; remote stop bricht ab.")
                end
            elseif state.phase~="confirm" then prompted=nil end
            sleep(3)
        end
    elseif kind=="ja" then
        if not approval then
            local state=readLive(base,key,host)
            if state.phase~="confirm" or not isTicket(state.approval) then fail("A wartet gerade nicht auf JA.") end
            approval=state.approval
        end
        kind="confirm"
    end
    if kind~="play" and kind~="playlist" and kind~="next" and kind~="stop" and kind~="confirm" then
        fail("tape_video remote play | playlist | next | stop | status | live | ja")
    end
    if (kind=="play" or kind=="playlist") and not url then fail("YouTube-Link fehlt.") end
    mode=mode or "wall20"
    if not WALL_FPS[mode] then fail("Wandmodus: wall, wall10 oder wall20.") end
    return radio(function()
        local result=request(base,key,"/control",{host=host,client=os.getComputerID(),
            action=kind,url=url,size=mode,approval=approval})
        if not isTicket(result.ticket) then fail("Ungueltige Antwort vom Windows-Starter.") end
        rednet.send(host,result.ticket,REMOTE_PROTOCOL)
        local untilTime=os.clock()+8
        while os.clock()<untilTime do
            local from,ack=rednet.receive(REMOTE_ACK,math.max(0.05,untilTime-os.clock()))
            if not from then break end
            if from==host and type(ack)=="table" and ack.ticket==result.ticket and type(ack.message)=="string" then
                local message=ack.message:sub(1,180)
                if not quiet then print(message) end
                return message
            end
        end
        fail("Keine Antwort von A. Pruefe Host-Programm, IDs und linke Ender Modems.")
    end)
end

local MENU_MODE = "tape_video.menuMode"
local function remoteMenu(name)
    local host=remoteId(settings.get(REMOTE_HOST_SETTING))
    if not host then fail("Auf B zuerst: tape_video remoteconfig ID-VON-A") end
    local base,key=remoteConnection()
    local terminal=term.current()
    local screen=terminal
    if name then
        if peripheral.getType(name)~="monitor" then fail("Monitor nicht gefunden: "..name) end
        screen=peripheral.wrap(name)
    end
    if not screen.isColor() then fail("Das Klickmenue braucht einen Advanced Computer/Monitor.") end

    local oldBg,oldFg=screen.getBackgroundColor(),screen.getTextColor()
    local oldScale=name and screen.getTextScale() or nil
    local oldBlink=screen.getCursorBlink and screen.getCursorBlink()
    local status,netError,message,confirmed={},nil,nil,nil
    local mode=settings.get(MENU_MODE) or "wall20"
    if not WALL_FPS[mode] then mode="wall20" end
    local actionMap={}
    local w,h
    local phaseLabel={arming="Auf A mit JA freigeben",idle="Bereit",
        prepare="Video wird vorbereitet",confirm="Kassettenfreigabe offen",writing="Ton wird geschrieben",playing="Wiedergabe"}

    local function fit()
        w,h=screen.getSize()
        if (w<24 or h<13) and name and screen.getTextScale()~=0.5 then
            screen.setTextScale(0.5)
            w,h=screen.getSize()
        end
        if w<24 or h<13 then fail("Menue braucht mindestens 24x13 Textfelder auf dem Display.") end
    end

    local function line(x,y,sz,label,bg,fg,center)
        if sz<=0 then return end
        local text=tostring(label or ""):gsub("[%z\1-\31\127-\255]"," "):sub(1,sz)
        local left=center and math.floor((sz-#text)/2) or 0
        screen.setCursorPos(x,y)
        screen.setBackgroundColor(bg)
        screen.setTextColor(fg)
        screen.write(string.rep(" ",left)..text..string.rep(" ",sz-#text-left))
    end

    local function refresh()
        local ok,s=pcall(readLive,base,key,host)
        if not ok then
            if tostring(s):find("Terminated",1,true) then error(s,0) end
            status,netError={},tostring(s)
        else
            status,netError=s,nil
        end
    end
    local function canApprove()
        return status.online and status.phase=="confirm" and isTicket(status.approval)
            and status.approval~=confirmed
    end
    local function render()
        fit()
        if screen.setCursorBlink then screen.setCursorBlink(false) end
        actionMap={}
        screen.setBackgroundColor(colors.black)
        screen.clear()
        local bright=colors.white
        line(1,1,w," VIDEOWAND | FERNBEDIENUNG",colors.gray,colors.lightBlue)
        local phase=status.online and (phaseLabel[status.phase] or "?") or "Nicht erreichbar"
        line(1,2,w," A #"..host..": "..phase,colors.black,status.online and colors.lime or colors.orange)
        local title=status.title or (status.online and "Quelle: YouTube" or "Host starten und Bridge pruefen")
        if status.clip and status.total and status.total>1 then
            title=status.clip.."/"..status.total.." "..title
        end
        line(1,3,w," "..title,colors.black,bright)
        local detail=""
        if status.phase=="playing" then
            detail=timeLabel(status.position).." / "..timeLabel(status.duration)
        elseif status.phase=="writing" then
            detail="Ton: "..tostring(status.audio or 0).."% geschrieben"
        elseif status.phase=="confirm" then
            detail=canApprove() and "JA = Kassetten beschreiben" or "Antwort wird erwartet ..."
        elseif status.phase=="prepare" and type(status.windows)=="table" then
            detail=status.windows.seconds and ("Bild: "..timeLabel(status.windows.seconds)..conversionPercent(status.windows))
                or status.windows.message or "Windows arbeitet ..."
        end
        line(1,4,w," "..detail,colors.black,colors.lightGray)

        local col=math.floor((w-3)/2)
        local function button(id,label,x,y,size,enabled,bg)
            local fill=enabled and bg or colors.gray
            local fg=enabled and bright or colors.lightGray
            if enabled and (bg==colors.lime or bg==colors.yellow) then fg=colors.black end
            for dy=0,1 do
                line(x,y+dy,size,dy==0 and label or "",fill,fg,true)
            end
            if enabled then actionMap[#actionMap+1]={id=id,x=x,y=y,w=size} end
        end
        local right=col+3
        button("play","Video",2,5,col,true,colors.blue)
        button("playlist","Playlist",right,5,w-right,true,colors.purple)
        button("next","Weiter",2,7,col,true,colors.cyan)
        button("stop","Stopp",right,7,w-right,true,colors.red)
        button("ja","JA",2,9,col,canApprove(),colors.lime)
        button("mode",WALL_FPS[mode].." FPS",right,9,w-right,true,colors.gray)
        button("refresh","Status",2,11,col,true,colors.gray)
        button("quit","Schliessen",right,11,w-right,true,colors.gray)
        local note=message or netError or status.note or (name and "Link am Computer B eingeben" or "Button anklicken")
        for y=13,h do
            local start=(y-13)*(w-2)+1
            if start>#note then break end
            line(1,y,w," "..note:sub(start,start+w-3),colors.black,colors.lightGray)
        end
    end

    local function doAction(id)
        if id=="quit" then return false end
        message=nil
        if id=="mode" then
            mode=mode=="wall20" and "wall10" or (mode=="wall10" and "wall" or "wall20")
            settings.set(MENU_MODE,mode)
            if not settings.save() then message="FPS gewaehlt, aber nicht gespeichert." end
        elseif id~="refresh" then
            local url
            if id=="play" or id=="playlist" then
                if name then
                    line(1,4,w," Link am Computer B eingeben",colors.black,colors.yellow)
                end
                terminal.setBackgroundColor(colors.black)
                terminal.setTextColor(colors.white)
                terminal.clear(); terminal.setCursorPos(1,1)
                print(id=="play" and "YouTube-Einzelvideo" or "YouTube-Playlist")
                print("Link mit Strg+V einfuegen.")
                print("Leer + Enter = zurueck.")
                url=ask("Link: ")
                if name then
                    terminal.clear(); terminal.setCursorPos(1,1)
                    print("Videowand-Menue auf "..name..". Strg+T beendet es.")
                end
                if url=="" then refresh(); return true end
                if #url>1024 or not url:lower():match("^https://") or url:find("[%s%c]") then
                    message="Bitte einen kompletten YouTube-HTTPS-Link einfuegen."
                    return true
                end
            end
            local approval=id=="ja" and canApprove() and status.approval or nil
            if id~="ja" or approval then
                local ok,result=pcall(runClient,id,url,mode,approval,true)
                if not ok and tostring(result):find("Terminated",1,true) then error(result,0) end
                message=ok and result or tostring(result)
                if id=="ja" and ok and result:find("JA angenommen",1,true) then confirmed=approval end
            end
        end
        refresh()
        return true
    end

    local timer
    local ok,err=pcall(function()
        fit()
        if name then print("Videowand-Menue auf "..name..". Strg+T beendet es.") end
        refresh(); render()
        timer=os.startTimer(3)
        while true do
            local e,a,b,c=os.pullEvent()
            if e=="timer" and a==timer then
                refresh(); render()
                timer=os.startTimer(3)
            elseif (e=="term_resize" and not name) or (e=="monitor_resize" and a==name) then
                render()
            elseif (e=="mouse_click" and not name and a==1) or (e=="monitor_touch" and name and a==name) then
                local id
                for _,bnd in ipairs(actionMap) do
                    if b>=bnd.x and b<bnd.x+bnd.w and c>=bnd.y and c<=bnd.y+1 then id=bnd.id; break end
                end
                if id then
                    if not doAction(id) then return end
                    render()
                end
            elseif e=="char" and a:lower()=="q" then return
            elseif e=="peripheral_detach" and name and a==name then fail("Menue-Monitor getrennt.") end
        end
    end)
    if timer and os.cancelTimer then os.cancelTimer(timer) end
    pcall(function()
        if oldScale and screen.getTextScale()~=oldScale then screen.setTextScale(oldScale) end
        screen.setBackgroundColor(oldBg)
        screen.setTextColor(oldFg)
        screen.clear()
        screen.setCursorPos(1,1)
        if screen.setCursorBlink and oldBlink~=nil then screen.setCursorBlink(oldBlink) end
    end)
    if not ok and not tostring(err):find("Terminated",1,true) then error(err,0) end
end

local DRIVE_SETTING = "tape_video.drive_mode"
local DUAL_AUDIO_RATE = {["48"]=48000, ["65"]=65536, ["96"]=96000}
local function driveRate(mode)
    return DUAL_AUDIO_RATE[mode] or VIDEO_RATE
end
local function tapeSpeed(rate)
    -- Computronics 1.12: 1500 bytes per 250 ms at speed 1.
    return rate / 48000
end
local function hasTapeDrive(name)
    return peripheral.getType(name) == "tape_drive"
end

local function driveMode()
    return settings.get(DRIVE_SETTING) or
        (hasTapeDrive("bottom") and hasTapeDrive("right") and "65" or "single")
end

local function driveStatus(value)
    if value then
        if not DUAL_AUDIO_RATE[value] and value~="single" and value~="auto" then
            fail("tape_video drives [48|65|96|single|auto]")
        end
        if value=="auto" then settings.unset(DRIVE_SETTING)
        else settings.set(DRIVE_SETTING,value) end
        if not settings.save() then fail("Laufwerksmodus konnte nicht gespeichert werden.") end
    end
    local mode=driveMode()
    print(mode=="single" and "Einzelmodus (96 kHz)" or
        ("Zwei Laufwerke: "..tostring(driveRate(mode)).." Hz (bottom -> right)"))
    local names=mode=="single" and {hasTapeDrive("bottom") and "bottom" or DEFAULT_DRIVE} or {"bottom","right"}
    local bps=driveRate(mode)/8
    local combined=0
    for _,name in ipairs(names) do
        local t=hasTapeDrive(name) and peripheral.wrap(name)
        local c=t and t.isReady() and t.getSize() or 0
        combined=combined+c
        print(name..": "..(c>0 and (tostring(c).." Bytes | "..timeLabel(math.floor(c/bps))) or "Laufwerk oder Kassette fehlt"))
    end
    print("Obergrenze pro Video: "..timeLabel(math.min(mode=="single" and MAX_SECONDS or 7680,math.floor(combined/bps))))
end

local function bindDrives()
    local mode=driveMode()
    local names=mode=="single" and {hasTapeDrive("bottom") and "bottom" or DEFAULT_DRIVE} or {"bottom","right"}
    local decks={}
    for i,name in ipairs(names) do
        if not hasTapeDrive(name) then fail("Tape Drive nicht gefunden: "..name) end
        local t=peripheral.wrap(name)
        if not t or not t.isReady() then fail("Entbehrliche Kassette in "..name.." einlegen.") end
        local cap=t.getSize()
        if not integer(cap,2,2147483647) then fail("Ungueltige Bandgroesse: "..name) end
        decks[i]={t=t,name=name,cap=cap,label=t.getLabel()}
    end
    return decks,driveRate(mode)
end

local function sameDeck(d)
    return hasTapeDrive(d.name) and d.t.isReady() and d.t.getSize()==d.cap and d.t.getLabel()==d.label
end

local function runHost(v, play)
    local client=remoteId(v)
    if not client then fail("Befehl auf A: tape_video host ID-VON-B") end
    local base,key=remoteConnection()
    loadWall()
    local decks,rate=bindDrives()
    local function sameDecks()
        for _,d in ipairs(decks) do if not sameDeck(d) then return false end end
        return true
    end
    local pending,busy
    local host=os.getComputerID()
    radio(function()
        local function report()
            while true do
                local r=remoteSession
                local ok,err=pcall(request,base,key,"/control/status/write",{host=host,client=client,
                    phase=r.phase,job=r.job,next_job=r.next_job,clip=r.clip,total=r.total,
                    approval=r.phase=="confirm" and r.approval or nil,
                    title=r.title,note=r.note,audio=r.audio,position=r.position,duration=r.duration})
                if not ok and tostring(err):find("Terminated",1,true) then error(err,0) end
                sleep(3)
            end
        end
        remoteSession={phase="arming"}
        local approved
        print("Fernsteuerung von B (ID "..client.."). Clips ueberschreiben die eingelegten Kassetten bei Bedarf.")
        parallel.waitForAny(function()
            approved=ask("Nur mit entbehrlicher Kassette. Freigeben? JA tippen: "):upper()=="JA"
        end,report)
        if not approved then remoteSession=nil; return end
        if not sameDecks() then fail("Kassette hat sich geaendert. Host neu starten.") end
        local tag=" [F"..tostring(os.epoch and os.epoch("utc") or os.clock()).."]"
        for _,d in ipairs(decks) do
            d.t.stop()
            d.label="Fernsteuerung "..d.name..tag
            d.t.setLabel(d.label)
        end
        remoteSession={decks=decks,rate=rate,tag=tag,phase="idle"}
        print("Host A bereit. Strg+T beendet die Fernsteuerung.")
        local function queue()
            while true do
                local from,ticket=rednet.receive(REMOTE_PROTOCOL)
                if from==client and isTicket(ticket) then
                    local ok,reply=pcall(request,base,key,"/control/take",{host=host,client=client,ticket=ticket})
                    if not ok and tostring(reply):find("Terminated",1,true) then error(reply,0) end
                    local action=ok and type(reply.command)=="table" and reply.command
                    if action then
                        local msg
                        if action.action=="play" or action.action=="playlist" then
                            if busy or pending then msg="A ist beschaeftigt. Erst remote stop verwenden."
                            elseif not sameDecks() then
                                msg="Kassette geaendert. Host auf A neu starten und freigeben."
                            elseif type(action.url)=="string" and WALL_FPS[action.size] then
                                action.approval=ticket
                                pending=action
                                os.queueEvent("tape_remote_request")
                                msg="Start angenommen. remote live zeigt den Fortschritt und fragt nach JA."
                            end
                        elseif action.action=="confirm" then
                            if busy and remoteSession.phase=="confirm" and remoteSession.approval==action.approval and remoteSession.signal~="stop" then
                                remoteSession.approved=true; msg="JA angenommen. A schreibt die Kassette."
                            else msg="A wartet fuer diesen Clip nicht mehr auf JA." end
                        elseif action.action=="stop" then
                            if busy then
                                remoteSession.signal="stop"
                                msg=remoteSession.phase=="writing" and "Stop vorgemerkt. A schreibt die Tonspur sicher zu Ende." or "A stoppt die Wiedergabe."
                            elseif pending then pending=nil; msg="Start abgebrochen."
                            else msg="Es laeuft gerade kein Video." end
                        elseif action.action=="next" then
                            if busy and remoteSession.playlist and remoteSession.phase=="playing" and remoteSession.signal~="stop" then
                                remoteSession.signal="next"; msg="A springt zum naechsten Playlist-Clip."
                            else msg="Naechster Clip geht nur waehrend einer Playlist-Wiedergabe." end
                        end
                        rednet.send(client,{ticket=ticket,message=msg or "Befehl nicht erkannt."},REMOTE_ACK)
                    end
                end
            end
        end
        local function worker()
            while true do
                if not pending then os.pullEvent("tape_remote_request") end
                if pending then
                    local job=pending
                    pending=nil
                    busy=true
                    remoteSession.signal,remoteSession.phase=nil,"prepare"
                    remoteSession.approved,remoteSession.approval,remoteSession.note=false,job.approval,nil
                    remoteSession.playlist=job.action=="playlist"
                    local av=remoteSession.playlist and {"playlist",job.url,job.size} or {job.url,job.size}
                    local ok,why=pcall(play,av)
                    busy=false
                    remoteSession.note = not ok and tostring(why):sub(1,100) or
                        (remoteSession.signal=="stop" and "Wiedergabe gestoppt." or remoteSession.note)
                    remoteSession.signal,remoteSession.phase=nil,"idle"
                    remoteSession.job,remoteSession.next_job,remoteSession.approval=nil,nil,nil
                    remoteSession.position,remoteSession.duration=nil,nil
                    if not ok then
                        if tostring(why):find("Terminated",1,true) then error(why,0) end
                        printError(tostring(why))
                    end
                    print("Host A wartet auf den naechsten Befehl.")
                end
            end
        end
        local ok,why=pcall(parallel.waitForAny,worker,queue,report)
        remoteSession=nil
        if not ok then error(why,0) end
    end)
end

local function main(args)
    if not args[1] then
        print("tape_video setup | wallsetup | walltest | wallfilltest")
        print("tape_video host ID-VON-B | remoteconfig ID-VON-A")
        print('tape_video remote play "VIDEO-LINK" | playlist "LINK" | next | stop')
        print('tape_video remote live | status | ja')
        print('tape_video menu [MONITORNAME]   (auf B)')
        print('tape_video "VIDEO-LINK" wall   (auch wall10 / wall20)')
        print("tape_video drives [48|65|96|single|auto] | dualdemo wall")
        print("tape_video demo wall")
        print("tape_video demo [MONITORNAME] [hd|hd10|gross]")
        print("tape_video demo-playlist [MONITORNAME] [hd|hd10|gross]")
        print('tape_video playlist "PLAYLIST-LINK" [MONITORNAME] [hd|hd10|gross]')
        print('tape_video "https://youtu.be/VIDEO_ID" [MONITORNAME] [hd|hd10|gross]')
        return
    end
    if args[1] == "drives" then driveStatus(args[2]); return end
    if args[1] == "remoteconfig" then configureRemote(args[2]); return end
    if args[1] == "wallsetup" then setupWall(); return end
    if args[1] == "wallfilltest" then wallFillTest(); return end
    if args[1] == "walltest" then
        for i,m in ipairs(loadWall()) do
            local ok, why=labelPanel(m,i)
            if not ok then fail("Monitor #"..i..": "..tostring(why)) end
        end
        print("Soll: oben links #1, oben rechts #8, unten links #41, unten rechts #48.")
        return
    end
    if not http or not http.get or not http.post then fail("HTTP ist auf diesem Computer deaktiviert.") end

    if args[1] == "host" then runHost(args[2],main); return end
    if args[1] == "menu" then remoteMenu(args[2]); return end
    if args[1] == "remote" then runClient(args[2],args[3],args[4]); return end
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
    local accepted = {normal=true,gross=true,hd=true,hd10=true,wall=true,wall10=true,wall20=true}
    if accepted[name] then sizeMode, name = name, nil end
    if not accepted[sizeMode] then fail("Bildmodus: normal, gross, hd, hd10, wall, wall10 oder wall20.") end
    local wallFps = WALL_FPS[sizeMode]
    local hq = wallFps or sizeMode == "hd" or sizeMode == "hd10"
    local mon, monName
    if wallFps then
        if name then fail("Im Wand-Modus keinen Monitornamen angeben.") end
        mon,monName=wallMonitor(loadWall()),"Monitorwand (48 Flaechen)"
    else
        mon,monName=selectMonitor(name)
        if not mon.blit or not mon.getTextScale or not mon.getPaletteColor or not mon.setPaletteColor then
            fail("Dieser Monitor bietet die benoetigten Farb- und Zeichenfunktionen nicht.")
        end
    end
    local decks, rate
    if remoteSession then decks,rate=remoteSession.decks,remoteSession.rate
    else decks,rate=bindDrives() end
    local dual=#decks==2
    local dualDemo=args[1]=="dualdemo"
    if dualDemo and not dual then fail("dualdemo benoetigt bottom und right; siehe tape_video drives.") end
    local bps=rate/8
    local totalCapacity=0
    for _,d in ipairs(decks) do totalCapacity=totalCapacity+d.cap end
    local maxSeconds=dual and math.min(7680,math.floor(totalCapacity/bps)) or MAX_SECONDS
    if maxSeconds<1 then fail("Die Kassetten sind zu klein.") end
    local deckNames=dual and "bottom -> right" or decks[1].name
    local targetCols,targetRows
    if wallFps then
        targetCols,targetRows=mon.getSize()
        print("Wand: "..(targetCols*2).."x"..(targetRows*3).." | "..wallFps.." FPS Ziel")
    elseif hq then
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
        if dual and mode~="playlist" then payload.rate,payload.max_seconds=rate,maxSeconds end
        local reply = request(base,key,"/jobs",payload)
        if type(reply.job) ~= "string" or #reply.job ~= 24 or not reply.job:match("^[0-9a-f]+$") then
            fail("Ungueltiger Auftrag.")
        end
        return reply
    end
    local function awaitJob(job)
        local state, lastStage
        for _ = 1, (dual and 9200 or 5100) do
            if remoteSession and remoteSession.signal=="stop" then fail("Fernsteuerung: gestoppt.") end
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
        local mode = (args[1] == "demo" or dualDemo) and "demo" or "video"
        queue[1] = {mode=mode,url=mode=="video" and args[1] or nil}
    end
    local sessionTag = remoteSession and remoteSession.tag or
        (playlist and (" [P"..tostring(os.epoch and os.epoch("utc") or os.clock()).."]") or "")
    if playlist and not remoteSession then
        print(#queue .. " Videos. Jeder Clip kann eingelegte Kassetten ueberschreiben.")
        if ask("Nur mit entbehrlichen Kassetten. Zum Start JA tippen: "):upper() ~= "JA" then
            print("Abgebrochen. Nichts geschrieben."); return
        end
    end
    local completed = 0

    local function playClip(submission, nextEntry)
        local path = "/job/" .. submission.job
        if remoteSession then remoteSession.job=submission.job end
        print(submission.cached and "Video aus dem Windows-Cache." or "Windows-Bridge bereitet Bild und Ton vor ...")
        local state = awaitJob(submission.job)
        if state.state == "error" then
            if not playlist then fail(state.message or "Umwandlung fehlgeschlagen.") end
            print("Clip uebersprungen: " .. (state.message or "Umwandlung fehlgeschlagen."))
            return "skip"
        end

        local limitCols, limitRows, expectFps = 32,12,6
        if sizeMode == "gross" then limitCols,limitRows=64,24 end
        if hq then limitCols,limitRows,expectFps=targetCols,targetRows,(wallFps or (sizeMode == "hd" and 20 or 10)) end
        local prefix = 48
        if state.state ~= "ready" or state.mode ~= "video" or state.rate ~= rate or state.fps ~= expectFps
            or state.cols ~= limitCols or state.rows ~= limitRows or not integer(state.frames, 1, maxSeconds*expectFps)
            or not integer(state.size, 1, maxSeconds*bps) or not integer(state.video_part_frames, 1, 120)
            or not integer(state.audio_part_bytes, 8192, 400000)
            or state.palette_bytes ~= prefix then
            fail("Die Bridge liefert keine passenden Videodaten. Neue tape_bridge.py starten.")
        end
        if state.size > totalCapacity then
            fail("Ton ist groesser als alle eingelegten Kassetten zusammen.")
        end
        -- Computronics reserves the final byte on each tape for bulk transfers.
        -- At full capacity this drops at most one final byte per drive.
        local writeSize = math.min(state.size, totalCapacity-#decks)
        local firstLimit=decks[1].cap-1
        if dualDemo then firstLimit=math.min(firstLimit,math.floor(writeSize/2)) end
        if dual and writeSize-firstLimit>decks[2].cap-1 then
            fail("Zweite Kassette zu klein.")
        end
        local clips={{d=decks[1],size=math.min(firstLimit,writeSize),offset=0}}
        if writeSize>firstLimit then
            clips[2]={d=decks[2],size=writeSize-firstLimit,offset=firstLimit}
        end

        local cols, rows, fps = state.cols, state.rows, state.fps
        local rowSize, frameSize = cols * 3, cols * rows * 3
        local partFrames = state.video_part_frames
        local totalParts = math.ceil(state.frames / partFrames)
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
                    return data
                end
                if not ok and tostring(data):find("Terminated",1,true) then error(data,0) end
                lastError = ok and "Laenge stimmt nicht" or tostring(data)
                if attempt < 3 then sleep(0.5) end
            end
            fail("Tonabschnitt " .. p .. " konnte nicht geladen werden: " .. lastError)
        end
        print("Puffere den Videoanfang und pruefe den ersten Tonabschnitt ...")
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
        local function readAudio(offset,max)
            local p=math.floor(offset/state.audio_part_bytes)+1
            if p~=cachedPart then partData,cachedPart=getAudio(p),p end
            local index=offset%state.audio_part_bytes+1
            return partData:sub(index,index+max-1)
        end
        local title = tostring(state.title or "Tekkit Video"):gsub("[%z\1-\31\127-\255]", ""):sub(1,75)
        if title == "" then title = "Tekkit Video" end
        local seconds=math.ceil(state.frames/fps)
        if remoteSession then remoteSession.title,remoteSession.duration=title,seconds end
        print(string.format("Clip: %s (%d:%02d, %d Hz)",title,math.floor(seconds/60),seconds%60,rate))
        print("Monitor: " .. monName .. " | Ton: " .. (#clips==2 and deckNames or decks[1].name))
        print("Nur entbehrliche Kassetten verwenden. Nicht waehrend des Schreibens wechseln.")
        if remoteSession then
            if remoteSession.signal=="stop" then return "stop" end
            if not remoteSession.approved then
                remoteSession.phase="confirm"
                print("Warte auf JA vom Client B.")
                local untilTime=os.clock()+180
                while not remoteSession.approved and remoteSession.signal~="stop" and os.clock()<untilTime do sleep(0.25) end
                if remoteSession.signal=="stop" then return "stop" end
                if not remoteSession.approved then
                    remoteSession.note="Keine Bestaetigung. Kassette wurde nicht beschrieben."
                    return "stop"
                end
            end
        end
        if not remoteSession and not playlist and ask("Schreiben und abspielen? JA tippen: "):upper() ~= "JA" then
            print("Abgebrochen. Nichts geschrieben."); return "stop"
        end
        for _,d in ipairs(decks) do
            if not sameDeck(d) then fail("Kassette geaendert: "..d.name..". Neu starten.") end
        end

        local oldScale, oldBg, oldFg, oldWall
        local oldPalette = {}
        if wallFps then oldWall=mon.snapshot()
        else
            oldScale,oldBg,oldFg=mon.getTextScale(),mon.getBackgroundColor(),mon.getTextColor()
            for i=0,15 do oldPalette[i] = {mon.getPaletteColor(2^i)} end
        end
        local playing,cleared,finished=false,false,false
        local nextJob
        local success, issue = pcall(function()
            local w,h
            if wallFps then mon.init(); w,h=mon.getSize()
            else
                for _, scale in ipairs(hq and {0.5} or {3,2.5,2,1.5,1,0.5}) do
                    mon.setTextScale(scale)
                    w,h = mon.getSize()
                    if w >= cols and h >= rows then break end
                end
            end
            if w < cols or h < rows then
                fail("Monitor zu klein: " .. w .. "x" .. h .. " Textfelder. Brauche mindestens " .. cols .. "x" .. rows .. ".")
            end
            local x,y = math.floor((w-cols)/2)+1, math.floor((h-rows)/2)+1
            -- TAPE_FRAME_SKIP_V1: the audio playback clock never waits for video.
            local currentPart, palettePart = 1, nil
            local stalledSince, skippedFrames = nil, 0
            local activePalette, savedRows = {}, {}
            local function applyColor(i,rgb)
                if activePalette[i] ~= rgb then
                    mon.setPaletteColor(2^i,rgb)
                    activePalette[i] = rgb
                end
            end
            local function draw(frame)
                local part = math.floor((frame - 1) / partFrames) + 1
                -- Advance even if this part has not arrived, so the downloader
                -- can abandon expired parts instead of chasing old frames.
                if part > currentPart then
                    for n=currentPart,part-1 do
                        buffer[n]=nil
                        retryAfter[n]=nil
                    end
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
                return true
            end
            if remoteSession then remoteSession.phase,remoteSession.audio="writing",0 end
            local programmed,lastPercent=0,-10
            for i,c in ipairs(clips) do
                local d,t=c.d,c.d.t
                print("Schreibe Ton auf "..d.name.." ("..i.."/"..#clips..") ...")
                if not sameDeck(d) then fail("Kassette geaendert: "..d.name) end
                t.stop()
                t.seek(-d.cap)
                t.setLabel("[Ton unvollstaendig] "..d.name..sessionTag)
                d.label="[Ton unvollstaendig] "..d.name..sessionTag
                c.written=true
                local done,first,last,sample=0,"","",math.min(c.size,16)
                while done<c.size do
                    local data=readAudio(c.offset+done,math.min(16384,c.size-done))
                    if #data==0 then fail("Leerer Tonabschnitt.") end
                    if not sameDeck(d) then fail("Kassette entfernt: "..d.name) end
                    t.write(data)
                    if #first<sample then first=(first..data:sub(1,sample)):sub(1,sample) end
                    last=(last..data:sub(-sample)):sub(-sample)
                    done,programmed=done+#data,programmed+#data
                    local pct=math.floor(100*programmed/writeSize)
                    if remoteSession then remoteSession.audio=pct end
                    if pct>=lastPercent+10 or pct==100 then print(pct.."% Ton geschrieben"); lastPercent=pct end
                    sleep(0)
                end
                if not sameDeck(d) then fail("Kassette entfernt: "..d.name) end
                t.seek(-d.cap)
                if t.read(sample)~=first then fail("Bandpruefung am Anfang fehlgeschlagen: "..d.name) end
                t.seek(-d.cap)
                t.seek(c.size-sample)
                if t.read(sample)~=last then fail("Bandpruefung am Ende fehlgeschlagen: "..d.name) end
                t.seek(-d.cap)
                local label=("[Ton "..i.."/"..#clips.."] "..title):sub(1,75-#sessionTag)..sessionTag
                t.setLabel(label)
                d.label=label
            end
            if remoteSession then
                if remoteSession.signal=="stop" then return end
                remoteSession.phase="playing"
            end

            mon.setBackgroundColor(1) -- entry zero is black in this clip's palette
            mon.clear()
            cleared = true
            draw(1)
            print("Spielt. Strg+T gedrueckt halten zum Stoppen.")
            local function playback()
                local active=1
                local function startDeck(c)
                    local d,t=c.d,c.d.t
                    if not sameDeck(d) then fail("Kassette entfernt: "..d.name) end
                    c.previousSpeed=1
                    if t.getSpeed then
                        local ok,v=pcall(t.getSpeed)
                        if ok and type(v)=="number" and v>=0.25 and v<=2 then c.previousSpeed=v end
                    end
                    if t.setSpeed(tapeSpeed(rate))==false then
                        fail("Laufwerk akzeptiert das Tempo nicht: "..d.name)
                    end
                    c.speedSet=true
                    if t.play()==false then fail("Laufwerk startet nicht: "..d.name) end
                end
                playing=true
                startDeck(clips[1])
                local start,last=os.clock(),1
                local duration=math.max(state.frames/fps,state.size/bps)
                while os.clock()-start<duration do
                    local elapsed=os.clock()-start
                    if remoteSession then
                        remoteSession.position=math.min(remoteSession.duration,math.floor(elapsed))
                        if remoteSession.signal=="stop" then return end
                        if remoteSession.signal=="next" then
                            remoteSession.signal=nil
                            finished=true
                            return
                        end
                    end
                    local c=clips[active]
                    if not sameDeck(c.d) then fail("Kassette entfernt: "..c.d.name) end
                    local stopped=c.d.t.getState and c.d.t.getState()~="PLAYING"
                    local edge=(c.offset+c.size)/bps
                    if clips[active+1] and elapsed>=edge then
                        c.d.t.stop()
                        active=active+1
                        startDeck(clips[active])
                        print("Ton gewechselt auf "..clips[active].d.name..".")
                    elseif stopped and elapsed<edge-0.4 then
                        fail("Tonlaufwerk hat zu frueh gestoppt: "..c.d.name)
                    end
                    local frame = math.min(state.frames,math.floor((os.clock()-start)*fps+0.000001)+1)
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
            local function stageNext()
                local ok, result = pcall(submit,nextEntry.mode,nextEntry.url)
                if ok then
                    nextJob = result
                    if remoteSession then remoteSession.next_job=result.job end
                    print("Naechsten Clip auf Windows gestartet.")
                elseif tostring(result):find("Terminated",1,true) then
                    error(result,0)
                end
                while true do sleep(1) end
            end
            local tasks={playback}
            if totalParts>preloaded or initialFailed then
                for i=1,readers do tasks[#tasks+1]=prefetch end
            end
            if nextEntry then tasks[#tasks+1]=stageNext end
            if #tasks>1 then parallel.waitForAny(table.unpack(tasks)) else playback() end
        end)
        local didWrite=false
        for _,c in ipairs(clips) do
            didWrite=didWrite or c.written
            pcall(function()
                if c.written and sameDeck(c.d) then
                    c.d.t.stop()
                    c.d.t.seek(-c.d.cap)
                    if c.speedSet then c.d.t.setSpeed(c.previousSpeed) end
                end
            end)
        end
        if wallFps then mon.restore(oldWall,cleared) else
        pcall(function()
            for i=0,15 do mon.setPaletteColor(2^i,table.unpack(oldPalette[i])) end
            mon.setTextScale(oldScale)
            mon.setBackgroundColor(oldBg)
            mon.setTextColor(oldFg)
            if cleared then mon.clear(); mon.setCursorPos(1,1) end
        end)
        end
        if not success then
            if remoteSession and tostring(issue):find("Terminated",1,true) then error(issue,0) end
            if tostring(issue):find("Terminated",1,true) and playing then print("Wiedergabe gestoppt."); return "stop" end
            if didWrite and not playing then fail(tostring(issue) .. " Kassette kann teilweise beschrieben sein.") end
            fail(tostring(issue))
        end
        if not finished then print("Wiedergabe gestoppt."); return "stop" end
        print("Clip beendet. Verwendete Kassetten zurueckgespult.")
        return "done",nextJob
    end

    local nextJob
    for i,entry in ipairs(queue) do
        if remoteSession then
            if remoteSession.signal=="stop" then return end
            remoteSession.signal=nil
            remoteSession.phase="prepare"
            remoteSession.clip,remoteSession.total=i,#queue
            remoteSession.title,remoteSession.job,remoteSession.next_job=nil,nil,nil
            remoteSession.duration,remoteSession.position,remoteSession.audio=nil,nil,nil
        end
        if playlist then print(string.format("Playlist: %d / %d",i,#queue)) end
        local result
        result,nextJob = playClip(nextJob or submit(entry.mode,entry.url),queue[i+1])
        if result == "stop" then return end
        if result == "done" then completed = completed+1 end
    end
    if playlist then print(string.format("Playlist beendet: %d von %d abgespielt.",completed,#queue)) end
end

local ok, err = pcall(main,cli)
if not ok then printError(tostring(err)) end
