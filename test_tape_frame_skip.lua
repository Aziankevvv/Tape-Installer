-- Simulate generic numbered frames and an audio clock. No media or network.
local function read(path)
    local f=assert(io.open(path,"rb"));local s=f:read("*a");f:close();return s
end
local fname=arg[1] or "tape_video_wall.lua"
local s=read(fname)
local function between(a,b)
    local i=assert(s:find(a,1,true));local j=assert(s:find(b,i, true))
    return s:sub(i,j-1)
end
local drawCode=between("            -- TAPE_FRAME_SKIP_V1","            if remoteSession then remoteSession.phase,remoteSession.audio=")
local playbackCode=between("            local function playback()","            local function stageNext()")
local initCode=between("        -- Parallel initial fill","        local cachedPart, partData =")
local harness=[==[
local K=...
local state={frames=K.frames,size=K.frames*50}
local fps,bps,rate=20,1000,96000
local partFrames,preloaded,lookahead,readers=K.partFrames,K.lookahead,K.lookahead,K.readers
local totalParts=math.ceil(state.frames/partFrames)
preloaded=math.min(preloaded,totalParts)
local rows,cols,prefix,rowSize,frameSize=1,5,48,15,15
local now=0
local os={clock=function() return now end}
local function sleep(t) local _,main=coroutine.running(); if main then now=now+t else coroutine.yield(t) end end
local function fail(s) error(s,0) end
local function print(s) K.logs[#K.logs+1]=s end
local function makePart(n)
    local r=string.rep(string.char(0),48)
    for i=(n-1)*partFrames+1,math.min(n*partFrames,state.frames) do
        r=r..string.format("%05d",i).."0000000000"
    end
    return r
end
local buffer,inFlight,retryAfter={},{},{}
local attempts,live={},{}
local pending=0
local function fetchPart(n)
    assert(not live[n],"duplicate HTTP request")
    live[n]=true;pending=pending+1;K.peak=math.max(K.peak,pending)
    K.requests[#K.requests+1]={n=n,at=now}
    attempts[n]=(attempts[n] or 0)+1
    local wait,err=K.policy(n,attempts[n],now,K.initial)
    if wait and wait>0 then sleep(wait) end
    pending=pending-1;live[n]=nil
    if err then error(err,0) end
    return makePart(n)
end
local function schedule(all,limit,...)
    local ps,wake={},{}
    for i,fn in ipairs({...}) do ps[i]=coroutine.create(fn);wake[i]=now end
    while true do
        local i
        for j,t in ipairs(wake) do
            if t<math.huge and (not i or t<wake[i]) then i=j end
        end
        if not i then return end
        now=wake[i]; assert(now<=limit,"scheduler timeout")
        local ok,delay=coroutine.resume(ps[i]);assert(ok,delay)
        if coroutine.status(ps[i])=="dead" then
            wake[i]=math.huge
            if not all then return end
        else
            wake[i]=math.floor((now+(delay or 0))*1000+0.5)/1000
        end
    end
end
local parallel={waitForAll=function(...)schedule(true,120,...)end}
K.initial=true
]==]..initCode..[==[
K.initial=false
K.startTime=now
local mon={
    setPaletteColor=function() end,
    setCursorPos=function() end,
    blit=function(text,fg,bg)
        K.draws[#K.draws+1]={frame=tonumber(text),at=now-K.startTime}
    end,
}
local x,y=1,1
local tape={
    getSpeed=function()return 1 end,
    setSpeed=function()return true end,
    play=function()K.audioStarts=K.audioStarts+1;return true end,
    stop=function()K.audioStops=K.audioStops+1 end,
    getState=function()return "PLAYING" end,
}
local clips={{d={t=tape,name="test drive"},offset=0,size=state.size}}
local function sameDeck()return true end
local function tapeSpeed()return 2 end
local remoteSession=nil
local playing,finished=false,false
]==]..drawCode..playbackCode..[==[
assert(draw(1))
local tasks={playback}
for i=1,readers do tasks[#tasks+1]=prefetch end
schedule(false,K.startTime+state.frames/20+1,table.unpack(tasks))
assert(finished)
K.endTime=now-K.startTime
K.buffer=buffer
return K
]==]
local run=assert(load(harness,"@frame_skip_harness"))
local function scenario(name,policy,readers,frames,lookahead)
    local k=run{policy=policy,logs={},draws={},requests={},audioStarts=0,audioStops=0,
        peak=0,frames=frames or 1200,partFrames=12,readers=readers or 4,lookahead=lookahead or 9}
    assert(k.audioStarts==1 and k.audioStops==0,"audio interrupted")
    assert(k.endTime>=k.frames/20-1e-6 and k.endTime<k.frames/20+.1,"playback time changed")
    for j,d in ipairs(k.draws) do
        assert(d.frame==math.min(k.frames,math.floor(d.at*20+0.000001)+1),"stale video frame")
        if j>1 then assert(d.frame>k.draws[j-1].frame,"video clock went backwards") end
    end
    assert(k.peak<=k.readers,"too many parallel requests")
    print(name..": "..#k.draws.."/"..k.frames.." frames; peak "..k.peak.." HTTP; audio continuous")
    return k
end
local fast=scenario("Normal",function()return .05 end)
assert(#fast.draws==fast.frames and fast.peak==4)
-- Actual wall20 bridge uses 12 frames per segment (0.6 seconds).
-- 1.15s/request is too slow sequentially, but four in flight easily keep up.
local solo=scenario("Sequential slow reference",function()return 1.15 end,1,1200,5)
local slow=scenario("Parallel slow",function()return 1.15 end)
assert(#solo.draws<500 and #slow.draws==slow.frames)
local delayed=scenario("One delayed part",function(n,a,now,initial)return not initial and n==10 and 3.9 or .3 end)
assert(#delayed.draws>=delayed.frames-12 and delayed.draws[#delayed.draws].frame==delayed.frames)
local failed=scenario("Broken part",function(n,a,now,initial)return .1,not initial and n==10 and "HTTP failed" or nil end)
assert(#failed.draws==failed.frames-12 and failed.draws[#failed.draws].frame==failed.frames)
local blackout=scenario("Temporary outage",function(n,a,now,initial)return .15,not initial and now<12 and "HTTP failed" or nil end)
assert(#blackout.draws<blackout.frames and blackout.draws[#blackout.draws].frame==blackout.frames)
local offline=scenario("Video unavailable",function(n,a,now,initial)return .1,not initial and "HTTP failed" or nil end,4,240)
assert(#offline.draws==108)
for _,k in ipairs({solo,failed,blackout,offline}) do
    assert(table.concat(k.logs," "):find("uebersprungen",1,true),"no skipped-frame report")
end
local small=scenario("Short clip",function() return .1 end,4,24)
assert(#small.draws==24 and small.peak==2)
print("Parallel buffer and frame skip tests passed.")
