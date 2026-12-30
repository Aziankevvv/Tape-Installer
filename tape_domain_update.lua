-- Enable one explicitly chosen HTTPS bridge hostname in the installed Tape Video client.
-- Never changes saved wall layout, pairing, existing settings, or credentials.
local target,program=...
assert(type(target)=="string","Usage: tape_domain_update HTTPS_HOST [PROGRAM]")
target=target:lower():gsub("/+$","")
local host=target:match("^https://([a-z0-9][a-z0-9%.%-]*[a-z0-9])$")
assert(host and #host<=253 and host:find("%.") and not host:find("..",1,true),"Enter an HTTPS hostname without port, path or credentials")
assert(not host:match("^%d+%.%d+%.%d+%.%d+$"),"Use a DNS hostname, not an IP")
for label in host:gmatch("[^.]+")do assert(#label<=63 and not label:match("^%-")and not label:match("%-$"),"Invalid DNS label")end
program=program or "tape_video"
assert(program=="tape_video"or program=="tape_videoHost"or program=="tape_youtube","Unsupported program name")
local path=shell.resolveProgram(program)
assert(path and fs.exists(path)and not fs.isDir(path),"Program not installed: "..program)
local function read(p)local f=assert(fs.open(p,"r"));local s=f.readAll();f.close();return s end
local function write(p,s)local f=assert(fs.open(p,"w"));f.write(s);f.close()end
local s=read(path)
local old=[[if not value:match("^https://[a-z0-9][a-z0-9%-]*%.trycloudflare%.com$") then]]
local replacement='if value ~= "'..target..'" and not value:match("^https://[a-z0-9][a-z0-9%-]*%.trycloudflare%.com$") then'
if s:find(replacement,1,true)then print("Domain already enabled: "..target);return end
local a,b=s:find(old,1,true)
assert(a and not s:find(old,b+1,true),"Unrecognized URL validator; program unchanged")
local data=s:sub(1,a-1)..replacement..s:sub(b+1)
local oldHint="Die komplette https://...trycloudflare.com-Adresse ohne /ping.txt eingeben."
local h,j=data:find(oldHint,1,true)
if h then data=data:sub(1,h-1).."HTTPS-Adresse ohne Pfad eingeben (freigegebene Domain oder Quick Tunnel)."..data:sub(j+1)end
assert(load(data,"@"..path,"t",_ENV),"Patched program failed Lua syntax check")
local backup,tmp=path..".domain_backup",path..".domain_tmp"
assert(not fs.exists(backup)and not fs.exists(tmp),"Backup or incomplete update exists; preserve it")
local free=fs.getFreeSpace("/")
assert(free=="unlimited"or free>=#data+1024,"Not enough space for reversible update")
write(tmp,data);assert(read(tmp)==data,"Update verification failed")
fs.move(path,backup)
local ok,e=pcall(fs.move,tmp,path)
if not ok then
 if not fs.exists(path)then fs.move(backup,path)end
 error(e,0)
end
assert(read(path)==data,"Installed file verification failed; original backup retained")
print("Domain enabled: "..target)
print("Run "..program.." setup to connect. Wall settings unchanged.")
