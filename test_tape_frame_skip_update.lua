local function read(p)
    local f=assert(io.open(p,"rb"));local s=f:read("*a");f:close();return s
end
-- Baseline: git show 917d04b6a39fbe311ee90b0e33043c018e805fb6:tape_video_wall.lua > before.lua
-- Run: lua test_tape_frame_skip_update.lua tape_domain_update.lua before.lua
local old=read(arg[2] or "before/tape_video_wall.lua")
-- Expected V1: git show 89577a94140dd83520e3232d0cde830cfc7d7a16:tape_video_wall.lua > v1.lua
local updated=read(arg[3] or "before/v1.lua")
local setup=assert(loadfile("tape_frame_skip_update.lua"))
local domain=arg[1] and assert(loadfile(arg[1])) or nil
local files,failMove
local function reset(src) files={["tape_video.lua"]=src};failMove=false end
fs={
    exists=function(p) return files[p]~=nil end,
    isDir=function() return false end,
    getFreeSpace=function() return "unlimited" end,
    open=function(p,mode)
        if mode=="r" and not files[p] then return nil end
        local data=mode=="w" and "" or files[p]
        return {
            readAll=function() return data end,
            write=function(s) data=data..s end,
            close=function() if mode=="w" then files[p]=data end end,
        }
    end,
    move=function(a,b)
        assert(files[a] and not files[b])
        if failMove and b=="tape_video.lua" and a:find("_tmp",1,true) then
            failMove=false;error("test failure")
        end
        files[b]=files[a];files[a]=nil
    end,
    delete=function(p) files[p]=nil end,
}
shell={resolveProgram=function()return "tape_video.lua" end}
reset(old)
setup()
assert(files["tape_video.lua"]==updated)
assert(files["tape_video.lua.frame_skip_backup"]==old)
setup()
assert(not files["tape_video.lua.frame_skip_backup.1"])
reset("print('unknown version')")
assert(not pcall(setup))
assert(files["tape_video.lua"]=="print('unknown version')")
reset(old)
failMove=true
assert(not pcall(setup))
assert(files["tape_video.lua"]==old)
if domain then
    reset(old)
    domain("https://example.net")
    local patchedDomain=files["tape_video.lua"]
    setup()
    local first=files["tape_video.lua"]
    assert(first:find("https://example.net",1,true))
    assert(first:find("TAPE_FRAME_SKIP_V1",1,true))
    assert(files["tape_video.lua.frame_skip_backup"]==patchedDomain)
    reset(updated)
    domain("https://example.net")
    assert(files["tape_video.lua"]==first,"domain update and frame skip must commute")
end
print("Installer compatibility and rollback tests passed.")
