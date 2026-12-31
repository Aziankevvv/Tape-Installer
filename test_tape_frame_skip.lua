-- Simulate only generic numbered frames and a virtual audio clock. No media or network.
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
local harness=[==[
local K=...
local state={frames=160,size=8000}
local fps,bps,rate=20,1000,96000
local partFrames,preloaded,lookahead,totalParts=5,5,5,32
local rows,cols,prefix,rowSize,frameSize=1,3,48,9,9
local now=0
local os={clock=function() return now end}
local function sleep(t) coroutine.yield(t) end
local function fail(s) error(s,0) end
local function print(s) K.logs[#K.logs+1]=s end
local function makePart(n)
    local r=string.rep(string.char(0),48)
    for i=(n-1)*partFrames+1,n*partFrames do
        r=r..string.format("%03d",i).."000000"
    end
    return r
end
local buffer={}
for n=1,preloaded do buffer[n]=makePart(n) end
local attempts={}
local function fetchPart(n)
    K.requests[#K.requests+1]={n=n,at=now}
    attempts[n]=(attempts[n] or 0)+1
    local wait,err=K.policy(n,attempts[n],now)
    if wait and wait>0 then sleep(wait) end
    if err then error(err,0) end
    return makePart(n)
end
local mon={
    setPaletteColor=function() end,
    setCursorPos=function() end,
    blit=function(text,fg,bg)
        K.draws[#K.draws+1]={frame=tonumber(text),at=now}
    end,
}
local x,y=1,1
local tape={
    getSpeed=function() return 1 end,
    setSpeed=function() return true end,
    play=function() K.audioStarts=K.audioStarts+1;return true end,
    stop=function() K.audioStops=K.audioStops+1 end,
    getState=function() return "PLAYING" end,
}
local clips={{d={t=tape,name="test drive"},offset=0,size=state.size}}
local function sameDeck() return true end
local function tapeSpeed() return 2 end
local remoteSession=nil
local playing,finished=false,false
]==]..drawCode..playbackCode..[==[
assert(draw(1))
local ps={coroutine.create(playback),coroutine.create(prefetch)}
local wake={0,0}
while coroutine.status(ps[1])~="dead" do
    local i=wake[1]<=wake[2] and 1 or 2
    now=wake[i]
    assert(now<=9,"playback not completed")
    local ok,delay=coroutine.resume(ps[i])
    assert(ok,delay)
    wake[i]=coroutine.status(ps[i])=="dead" and math.huge or math.floor((now+(delay or 0))*1000+0.5)/1000
end
assert(finished)
K.endTime=now
K.buffer=buffer
return K
]==]
local run=assert(load(harness,"@frame_skip_harness"))
local function scenario(name,policy)
    local k=run{policy=policy,logs={},draws={},requests={},audioStarts=0,audioStops=0}
    assert(k.audioStarts==1 and k.audioStops==0,"audio interrupted")
    assert(k.endTime>=8 and k.endTime<8.1,"playback time changed")
    for j,d in ipairs(k.draws) do
        assert(d.frame==math.min(160,math.floor(d.at*20+0.000001)+1),"stale video frame")
        if j>1 then assert(d.frame>k.draws[j-1].frame,"video clock went backwards") end
    end
    print(name..": "..#k.draws.." frames, audio continuous, "..k.endTime.." sec")
    return k
end
local normal=scenario("Normal",function() return .01 end)
assert(#normal.draws==160)
local delayed=scenario("Late part",function(n) return n==6 and 2 or .01 end)
assert(#delayed.draws<160 and #delayed.draws>120)
assert(delayed.draws[#delayed.draws].frame==160)
for _,r in ipairs(delayed.requests) do
    if r.at>=2 then assert(r.n>=9,"expired part was fetched") end
end
local failed=scenario("One broken part",function(n) return .01,n==6 and "HTTP failed" or nil end)
assert(#failed.draws==155 and failed.draws[#failed.draws].frame==160)
local blackout=scenario("Temporary outage",function(n,a,now) return .01,now<3 and "HTTP failed" or nil end)
assert(#blackout.draws<160 and blackout.draws[#blackout.draws].frame==160)
local offline=scenario("Video unavailable",function() return .01,"HTTP failed" end)
assert(#offline.draws==25)
for _,k in ipairs({delayed,failed,blackout,offline}) do
    assert(table.concat(k.logs," "):find("uebersprungen",1,true),"no skipped-frame report")
end
print("Frame-skip playback tests passed.")
