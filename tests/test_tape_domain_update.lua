local source=[[local function makeUrl(value)
    value = value:gsub("/+$", ""):lower()
    if not value:match("^https://[a-z0-9][a-z0-9%-]*%.trycloudflare%.com$") then
        error("Die komplette https://...trycloudflare.com-Adresse ohne /ping.txt eingeben.")
    end
    return value
end
return makeUrl
]]
local f={["tape_video.lua"]=source,["saved-settings"]="untouched"}
local E=setmetatable({},{__index=_G});E._G=E;E.shell={resolveProgram=function()return "tape_video.lua"end};E.print=function()end
E.fs={exists=function(n)return f[n]~=nil end,isDir=function()return false end,getFreeSpace=function()return 100000 end,move=function(a,b)assert(f[a]and not f[b]);f[b]=f[a];f[a]=nil end,open=function(n,m)local s=m=="r"and f[n]or"";return{readAll=function()return s end,write=function(v)s=s..v end,close=function()if m=="w"then f[n]=s end end}end}
local function run(...)return assert(loadfile("tape_domain_update.lua","t",E))(...)end
for _,bad in ipairs({"http://demo.example.com","https://demo.example.com/path","https://user@demo.example.com","https://127.0.0.1","https://a..example.com"})do assert(not pcall(run,bad))end
assert(f["tape_video.lua"]==source);run("https://demo.example.com")
local make=assert(load(f["tape_video.lua"]))()
assert(make("https://demo.example.com")=="https://demo.example.com")
assert(make("https://old-test.trycloudflare.com")=="https://old-test.trycloudflare.com")
assert(not pcall(make,"https://other.example.com"))
assert(f["tape_video.lua.domain_backup"]==source and f["saved-settings"]=="untouched")
run("https://demo.example.com")
print("PASS: explicit hostname, old tunnel preserved, invalid URL rejected, original and settings preserved")
