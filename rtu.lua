-- Fusion RTU v0.0.1 (experimental) | CC:Tweaked | standalone RTU and commissioning client
local mode = ...
local cfgfile="/fusion-rtu.cfg"
local sides={"top","bottom","left","right","front","back"}
local function validSide(s)
  for _,v in ipairs(sides) do if v==s then return true end end
end
local function writefile(path,s)
  local f=assert(fs.open(path,"w"))
  f.write(s)
  f.close()
end
local function readfile(path)
  local f=assert(fs.open(path,"r"))
  local s=f.readAll()
  f.close()
  return s
end

local function installBoot()
  local hook="/startup/zz_fusion_rtu.lua"
  local script=[=[-- Fusion SCADA managed startup
if fs.exists("/rtu.lua") and fs.exists("/fusion-rtu.cfg") then
  shell.run("/rtu.lua")
end
]=]
  assert(fs.exists("/rtu.lua"),"Install the program at /rtu.lua first.")
  assert(settings.get("shell.allow_startup"),"CraftOS startup is disabled.")
  if fs.exists(hook) then
    assert(not fs.isDir(hook) and readfile(hook)==script,"Startup name conflict. Check "..hook)
    return
  end
  for _,path in ipairs({"/startup","/startup.lua"}) do
    if fs.exists(path) and not fs.isDir(path) then
      local text=readfile(path)
      if text:match([[^%s*shell%.run%(%s*["']/rtu%.lua["']%s*%)%s*$]]) then return end
      assert(path~="/startup","Existing /startup file. Add shell.run('/rtu.lua') manually.")
    end
  end
  if not fs.exists("/startup") then fs.makeDir("/startup") end
  writefile(hook,script)
end
local function enableBoot()
  local ok,err=pcall(installBoot)
  if ok then print("Autostart enabled.")
  else print("Autostart failed: "..tostring(err):gsub("^.-:%d+: *","")) end
end

-- SHA-256 and HMAC-SHA-256 (FIPS 180-4, RFC 2104). Binary strings internally.
local B=bit32
local xor,band,ror,shr=B.bxor,B.band,B.rrotate,B.rshift
local K={
  0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
  0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
  0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
  0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
  0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
  0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
  0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
  0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2}
local function pack(x)
  return string.char(shr(x,24),band(shr(x,16),255),band(shr(x,8),255),band(x,255))
end
local function sha(s)
  local H={0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19}
  s=s..string.char(128)..string.rep(string.char(0),(55-#s)%64+4)..pack(#s*8)
  for offset=1,#s,64 do
    local W={}
    for i=1,16 do
      local j=offset+4*(i-1)
      local a,b,c,d=s:byte(j,j+3)
      W[i]=((a*256+b)*256+c)*256+d
    end
    for i=17,64 do
      local x,y=W[i-15],W[i-2]
      W[i]=(W[i-16]+xor(ror(x,7),ror(x,18),shr(x,3))+W[i-7]+xor(ror(y,17),ror(y,19),shr(y,10)))%4294967296
    end
    local a,b,c,d,e,f,g,h=table.unpack(H)
    for i=1,64 do
      local t=h+xor(ror(e,6),ror(e,11),ror(e,25))+xor(band(e,f),band(B.bnot(e),g))+K[i]+W[i]
      local u=xor(ror(a,2),ror(a,13),ror(a,22))+xor(band(a,b),band(a,c),band(b,c))
      a,b,c,d,e,f,g,h=(t+u)%4294967296,a,b,c,(d+t)%4294967296,e,f,g
    end
    for i,v in ipairs({a,b,c,d,e,f,g,h}) do H[i]=(H[i]+v)%4294967296 end
  end
  for i=1,8 do H[i]=pack(H[i]) end
  return table.concat(H)
end
local function hmac(k,s)
  if #k>64 then k=sha(k) end
  local a,b={},{}
  for i=1,64 do
    local v=k:byte(i) or 0
    a[i],b[i]=string.char(xor(v,54)),string.char(xor(v,92))
  end
  return (sha(table.concat(b)..sha(table.concat(a)..s)):gsub(".",function(c) return ("%02x"):format(c:byte()) end))
end
local function checkMAC(a,b)
  if type(b)~="string" or #b~=#a then return false end
  local v=0
  for i=1,#a do v=B.bor(v,xor(a:byte(i),b:byte(i))) end
  return v==0
end
local function modemType(side)
  if not validSide(side) or not peripheral.hasType(side,"modem") then return end
  local ok,wireless=pcall(peripheral.call,side,"isWireless")
  if ok and type(wireless)=="boolean" then return wireless and "wireless" or "wired" end
end
local function modems()
  local r={wired={},wireless={}}
  for _,side in ipairs(sides) do
    local kind=modemType(side)
    if kind then table.insert(r[kind],side) end
  end
  return r
end
local function requireEnder(side)
  assert(modemType(side)=="wireless","Ender Modem missing on "..tostring(side)..". Reconnect it and restart.")
end
local function devices(side)
  assert(modemType(side)=="wired","Connect a wired modem for local equipment.")
  local r={amp={},cube={},tank={}}
  for _,n in ipairs(peripheral.call(side,"getNamesRemote")) do
    local m={}
    for _,v in ipairs(peripheral.call(side,"getMethodsRemote",n) or {}) do m[v]=true end
    if m.getTankCapacity and m.getChemicalTankCapacity and m.getStored then table.insert(r.tank,n) end
    if m.getEnergy and m.getMaxEnergy then
      if m.getMaxThreshold and m.getDelay then table.insert(r.amp,n)
      elseif m.getChargeItem and m.getDischargeItem then table.insert(r.cube,n) end
    end
  end
  return r
end
local function ask(label,default,secret)
  write(label..(default and " ["..default.."]" or "").."> ")
  local x=read(secret and "*" or nil)
  if x=="" then x=default end
  assert(x and #x>0,"Value required")
  return x
end
local function choose(label,t)
  print(label)
  for i,v in ipairs(t) do print(i.."  "..v) end
  assert(#t>0,"No match. Activate wired modems and run scan.")
  if #t==1 then return t[1] end
  return assert(t[tonumber(ask("Number"))],"Invalid choice")
end
local function ident(s)
  assert(s:match("^[%w_%-]+$") and #s<=24,"Use 1-24 letters, digits, - or _")
  return s
end
local function common()
  local c={}
  local radios=modems().wireless
  assert(#radios>0,"Ender Modem missing. Attach one for SCADA communication.")
  c.modem=choose("Ender Modem (wireless sides)",radios)
  assert(ask("Ender Modem on "..c.modem.."? y/n","n"):lower()=="y","Ender Modem required. Check the selected side.")
  c.system=ident(ask("System ID","Island"))
  c.unit=ident(ask("Reactor ID","R1"))
  c.channel=tonumber(ask("Modem channel","42420"))
  assert(c.channel and c.channel%1==0 and c.channel>=1 and c.channel<=65532,"Bad channel")
  local pass=ask("Shared passphrase (6+ characters)",nil,true)
  assert(#pass>=6,"Passphrase must be at least 6 characters")
  c.key=hmac(pass,"fusion-rtu/v1/"..c.system.."/"..c.unit)
  return c
end
local function validate(c)
  assert(c.amp or c.cube or c.dt or c.tank,"No function configured. Run rtu setup.")
  for _,side in pairs({c.laser,c.dt,c.waterSide,c.dumpSide}) do
    assert(validSide(side) and side~=c.modem and side~=c.wired,"Invalid output side")
  end
  if c.tank then
    assert(c.waterSide and c.waterSide~=c.laser and c.waterSide~=c.dt,"Use a separate freshwater side")
    assert(c.waterLow>0 and c.waterLow<c.waterHigh and c.waterHigh<=100,"Invalid water thresholds")
  end
  if c.dumpSide then
    assert(c.tank and c.dumpSide~=c.waterSide and c.dumpSide~=c.laser and c.dumpSide~=c.dt,"Use a separate dump side")
    assert(c.waterHigh<=c.dumpStop and c.dumpStop<c.dumpStart and c.dumpStart<=100,"Invalid dump thresholds")
  end
  if c.laser then
    assert(c.laser~=c.dt and c.amp,"Check laser settings")
    assert(c.low and c.high and c.low>0 and c.low<c.high,"Bad charge thresholds")
    assert(c.reserve and c.reserve>=0 and c.reserve<95,"Invalid reserve")
  end
end
local function outputs(c,l,d,fill,dump)
  -- Close the opposite branch before opening either pipe.
  if c.dumpSide and not dump then redstone.setOutput(c.dumpSide,c.dumpInvert==true) end
  if c.tank then redstone.setOutput(c.waterSide,(fill==true and not dump)~=(c.waterInvert==true)) end
  if c.dumpSide and dump then redstone.setOutput(c.dumpSide,c.dumpInvert~=true) end
  if c.laser then redstone.setOutput(c.laser,l~=(c.laserInvert==true)) end
  if c.dt then redstone.setOutput(c.dt,d~=(c.dtInvert==true)) end
end
local function waterLevel(c)
  local function get(method)
    return peripheral.call(c.wired,"callRemote",c.tank,method)
  end
  assert(get("isFormed")==true,"Tank unformed")
  local capacity,fluid=get("getTankCapacity"),get("getStored")
  assert(type(capacity)=="number" and capacity>0 and type(fluid)=="table","Tank unavailable")
  local amount=fluid.amount
  assert(type(amount)=="number" and amount>=0 and amount<=capacity,"Invalid tank reading")
  assert(amount==0 or fluid.name=="minecraft:water","Tank contains another fluid")
  return 100*amount/capacity
end
local function sample(c)
  if not c.amp and not c.cube then return {} end
  assert(modemType(c.wired)=="wired","Local wired modem missing. Check "..tostring(c.wired)..".")
  local function value(n,m)
    local x=peripheral.call(c.wired,"callRemote",n,m)
    assert(type(x)=="number" and x>=0 and x<1e18,"Bad energy reading")
    return x
  end
  local r={}
  if c.amp then
    r.ampJ,r.ampMaxJ=value(c.amp,"getEnergy"),value(c.amp,"getMaxEnergy")
    assert(r.ampMaxJ>0 and r.ampJ<=r.ampMaxJ,"Invalid amplifier reading")
    assert(not c.laser or r.ampMaxJ>=c.high*1e6,"Stop target exceeds amplifier capacity")
  end
  if c.cube then
    r.cubeJ,r.cubeMaxJ=value(c.cube,"getEnergy"),value(c.cube,"getMaxEnergy")
    assert(r.cubeMaxJ>0 and r.cubeJ<=r.cubeMaxJ,"Invalid cube reading")
  end
  return r
end
-- Setup uses the computer's own 51 x 19 terminal.
local function clearUI()
  term.setBackgroundColor(colors.black)
  term.setTextColor(colors.white)
  term.clear()
  term.setCursorPos(1,1)
end
local function setup(old)
  local w,h=term.getSize()
  assert(w>=45 and h>=18,"Use a full-size Advanced Computer terminal.")
  local c={}
  for k,v in pairs(old or {}) do c[k]=v end
  local laser,dt=c.laser~=nil,c.dt~=nil
  local drain,drainInv=c.dumpSide~=nil,c.dumpInvert~=false
  c.dumpStart,c.dumpStop=c.dumpStart or 90,c.dumpStop or 70
  local water,wInv=c.tank~=nil,c.waterInvert~=false
  c.waterLow,c.waterHigh=c.waterLow or 40,c.waterHigh or 60
  local amp,cube=c.amp~=nil,c.cube~=nil
  local lInv,dInv=not laser or c.laserInvert==true,not dt or c.dtInvert==true
  local confirm=false
  local originalSystem,originalUnit=c.system,c.unit
  c.system,c.unit,c.channel=c.system or "Island",c.unit or "R1",c.channel or 42420
  c.low,c.high,c.reserve=c.low or 1200,c.high or 1250,c.reserve or 20
  local page,focus,msg,pass=1,1,"",nil
  local titles={"Functions","Network","Equipment","Outputs","Overflow dump","Review"}
  local function line(y,s,fg,bg)
    term.setCursorPos(1,y)
    term.setBackgroundColor(bg or colors.black)
    term.setTextColor(fg or colors.white)
    term.write((s..string.rep(" ",w)):sub(1,w))
  end
  local function has(list,v)
    for i,x in ipairs(list) do if x==v then return i end end
  end
  local function polarity(inv) return inv and "HIGH = OFF" or "HIGH = ON" end
  local function keepKey()
    return c.key and originalSystem==c.system and originalUnit==c.unit
  end
  local function needWired() return amp or cube or laser or water end
  local function modemList()
    local m=modems()
    if #m.wireless==0 then error("Ender Modem missing. Attach one for SCADA communication.",0) end
    return m
  end
  local function finish()
    local f={system=c.system,unit=c.unit,channel=c.channel,modem=c.modem,armed=false}
    assert(confirm,"Confirm Ender Modem on Network page")
    requireEnder(c.modem)
    if pass then f.key=hmac(pass,"fusion-rtu/v1/"..f.system.."/"..f.unit)
    elseif keepKey() then f.key=c.key end
    assert(f.key,"Set a passphrase on Network page")
    if needWired() then
      f.wired=c.wired
      local dev=devices(c.wired)
      if amp or laser then
        assert(has(dev.amp,c.amp),"Select amplifier on Equipment page")
        f.amp=c.amp
      end
      if cube then
        assert(has(dev.cube,c.cube),"Select cube on Equipment page")
        f.cube=c.cube
      end
    end
    if laser then
      f.laser,f.laserInvert=c.laser,lInv
      f.low,f.high,f.reserve=c.low,c.high,cube and c.reserve or 0
      assert(f.laser,"Select laser side")
    end
    if dt then f.dt,f.dtInvert=c.dt,dInv; assert(f.dt,"Select D-T side") end
    if water then
      f.tank,f.waterSide,f.waterInvert=c.tank,c.waterSide,wInv
      f.waterLow,f.waterHigh=c.waterLow,c.waterHigh
      if drain then
        f.dumpSide,f.dumpInvert=c.dumpSide,drainInv
        f.dumpStart,f.dumpStop=c.dumpStart,c.dumpStop
      end
      waterLevel(f)
    end
    validate(f)
    for _,side in pairs({f.laser,f.dt,f.waterSide,f.dumpSide}) do
      assert(not peripheral.hasType(side,"modem"),"Modem conflict. Change output side.")
    end
    sample(f)
    writefile(cfgfile,textutils.serialize(f))
    outputs(f,false,false)
  end
  local function nextPage(step)
    repeat
      page=page+step
    until not ((page==3 and not needWired()) or (page==4 and not laser and not dt and not water)
      or (page==5 and not (water and drain)))
    focus=1
  end
  while true do
    local m=modemList()
    local rows={}
    local function row(label,value,action)
      rows[#rows+1]={label=label,value=tostring(value or "-"),action=action}
    end
    local function pick(label,k,list,changed)
      if not c[k] and #list==1 then c[k]=list[1] end
      local i=has(list,c[k])
      row(label,i and c[k] or "Select...",function()
        assert(#list>0,"No match. Check wiring, then retry.")
        c[k]=list[(i or 0)%#list+1]
        if changed then changed() end
      end)
    end
    local function field(label,k,kind)
      local secret=kind=="secret"
      local value=c[k]
      if secret then value=pass and "Changed" or keepKey() and "Saved" or "Required" end
      row(label,value,function()
        line(h-2," "..label.."  (blank keeps value)",colors.cyan)
        line(h-1,"")
        term.setCursorPos(2,h-1)
        local x=read(secret and "*" or nil)
        if x=="" then return end
        if secret then assert(#x>=6,"Use at least 6 characters");pass=x
        elseif kind=="id" then c[k]=ident(x)
        else
          local n=tonumber(x)
          assert(n and n>=0 and n<1e12,"Enter a valid number")
          if k=="channel" then assert(n>=1 and n<=65532 and n%1==0,"Channel must be 1 to 65532") end
          c[k]=n
        end
      end)
    end
    local function toggle(label,v,fn) row(label,v and "[x] ON" or "[ ] OFF",fn) end
    local hint=""
    if page==1 then
      toggle("Auto laser charging",laser,function() laser=not laser end)
      toggle("Amplifier readings",amp or laser,function()
        assert(not laser,"Charging requires amplifier readings")
        amp=not amp
      end)
      toggle("Energy Cube readings",cube,function() cube=not cube end)
      toggle("D-T valve control",dt,function() dt=not dt end)
      toggle("Coolant management",water,function() water=not water; if not water then drain=false end end)
      toggle("Overflow dump",drain,function() drain=not drain; water=water or drain end)
      hint="Select any combination. D-T is independent."
    elseif page==2 then
      field("System ID","system","id")
      field("Reactor ID","unit","id")
      field("Passphrase","pass","secret")
      field("Channel","channel")
      pick("Ender Modem side","modem",m.wireless,function() confirm=false end)
      toggle("Confirm Ender Modem",confirm,function() confirm=not confirm end)
      if needWired() then pick("Wired modem side","wired",m.wired,function() c.amp,c.cube,c.tank=nil,nil,nil end) end
      hint="Verify Ender type on the indicated side."
    elseif page==3 then
      local ok,dev=pcall(devices,c.wired)
      if not ok then dev={amp={},cube={},tank={}} end
      if amp or laser then pick("Laser Amplifier","amp",dev.amp) end
      if cube then pick("Energy Cube","cube",dev.cube) end
      if water then pick("Dynamic Tank","tank",dev.tank) end
      row("Scan again","Refresh",function() end)
      hint="Only equipment on the wired modem is listed."
    elseif page==4 then
      local function output(label,k,other,inv,flip)
        local list={}
        for _,side in ipairs(sides) do
          if side~=other and not (water and k~="waterSide" and side==c.waterSide) and not (k=="waterSide" and dt and side==c.dt) and not peripheral.hasType(side,"modem") then table.insert(list,side) end
        end
        pick(label.." side",k,list)
        row(label.." invert",polarity(inv),flip)
      end
      if laser then
        output("Laser","laser",dt and c.dt,lInv,function() lInv=not lInv end)
        field("Start below MJ","low")
        field("Stop at MJ","high")
        if cube then field("Cube reserve %","reserve") end
      end
      if dt then output("D-T","dt",laser and c.laser,dInv,function() dInv=not dInv end) end
      hint="Direct Mekanism cable or tube: HIGH = OFF."
      if water then
        output("Top-up","waterSide",laser and c.laser,wInv,function() wInv=not wInv end)
        field("Open below %","waterLow")
        field("Close at %","waterHigh")
        hint="Freshwater inlet only. Leave returns open."
      end
    elseif page==5 then
      local free={}
      for _,side in ipairs(sides) do
        if not peripheral.hasType(side,"modem") and side~=c.waterSide
          and not (laser and side==c.laser) and not (dt and side==c.dt) then
          table.insert(free,side)
        end
      end
      pick("Dump side","dumpSide",free)
      row("Dump invert",polarity(drainInv),function() drainInv=not drainInv end)
      field("Open at %","dumpStart")
      field("Close at %","dumpStop")
      hint="Limit drain flow. Power loss may open pipe."
    else
      row("System / reactor",c.system.." / "..c.unit)
      row("Ender / channel",c.modem.." / "..c.channel)
      if needWired() then row("Wired modem",c.wired) end
      if amp or laser then row("Amplifier",c.amp) end
      if cube then row("Cube",c.cube) end
      if laser then
        row("Laser "..c.laser,polarity(lInv))
        row("Start / stop (MJ)",c.low.." / "..c.high)
        if cube then row("Cube reserve",c.reserve.."%") end
      end
      if dt then row("D-T "..c.dt,polarity(dInv)) end
      if water then
        row("Top-up "..c.waterSide,polarity(wInv))
        if drain then
          row("Dump "..c.dumpSide,polarity(drainInv).." "..c.dumpStart.." -> "..c.dumpStop.."%")
        else
          row("Water band %",c.waterLow.." / "..c.waterHigh)
        end
      end
      row("Save disarmed","SAVE",finish)
      hint=(laser and lInv or dt and dInv or water and wInv or drain and drainInv) and "Power loss can reopen direct connections!" or "Outputs stay off until armed."
      focus=#rows
    end
    clearUI()
    line(1,"  FUSION  /  RTU SETUP                  "..page.." of "..#titles,colors.white,colors.blue)
    line(3,"  "..titles[page],colors.cyan)
    for i,r in ipairs(rows) do
      line(4+i,("  %-22s%s"):format(r.label,r.value),focus==i and colors.black or colors.white,focus==i and colors.cyan or colors.gray)
    end
    line(h-2," "..(msg~="" and msg or hint),msg~="" and colors.red or colors.yellow)
    line(h-1," Click or arrows + Enter to change",colors.lightGray)
    line(h,"  Q Cancel       B Back         "..(page==#titles and "S Save" or "N Next"),colors.white,colors.blue)
    local ev,k,x,y
    repeat ev,k,x,y=os.pullEvent() until ev=="key" or ev=="mouse_click" or ev=="peripheral_detach" or ev=="peripheral"
    local action
    if ev=="mouse_click" and k==1 then
      if y==h then action=x<16 and "quit" or x<31 and "back" or "next"
      elseif rows[y-4] and rows[y-4].action then focus=y-4;action="edit" end
    elseif ev=="key" then
      if k==keys.up then focus=(focus-2)%#rows+1
      elseif k==keys.down then focus=focus%#rows+1
      elseif k==keys.enter then action="edit"
      elseif k==keys.q then action="quit"
      elseif k==keys.b then action="back"
      elseif k==(page==#titles and keys.s or keys.n) then action="next" end
    end
    if action=="quit" then clearUI(); print("Cancelled. Settings unchanged.");return end
    if action then
      msg=""
      local saved=false
      local ok,err=pcall(function()
        if action=="back" then if page>1 then nextPage(-1) end
        elseif page==#titles then finish();saved=true
        elseif action=="edit" then rows[focus].action()
        else
          if page==1 then assert(laser or amp or cube or dt or water,"Select at least one function")
          elseif page==2 then
            assert(confirm and has(m.wireless,c.modem),"Confirm the Ender Modem side")
            assert(pass or keepKey(),"Enter the shared passphrase")
            assert(not needWired() or has(m.wired,c.wired),"Select a wired modem for equipment")
          elseif page==3 then
            local dev=devices(c.wired)
            assert(not (amp or laser) or has(dev.amp,c.amp),"Select a connected amplifier")
            assert(not cube or has(dev.cube,c.cube),"Select a connected cube")
            assert(not water or has(dev.tank,c.tank),"Select a connected Dynamic Tank")
          elseif page==4 then
            if water then
              assert(validSide(c.waterSide) and not peripheral.hasType(c.waterSide,"modem"),"Select top-up side")
              assert(not (laser and c.waterSide==c.laser or dt and c.waterSide==c.dt),"Use separate sides")
              assert(c.waterLow>0 and c.waterLow<c.waterHigh and c.waterHigh<=100,"Use 0 < open < close <= 100")
            end
            assert(not laser or (validSide(c.laser) and not peripheral.hasType(c.laser,"modem")),"Select laser side")
            assert(not dt or (validSide(c.dt) and not peripheral.hasType(c.dt,"modem")),"Select D-T side")
            assert(not (dt and laser and c.dt==c.laser),"Use separate sides")
            assert(not laser or c.low>0 and c.low<c.high,"Start must be positive and below stop")
            assert(not (laser and cube) or c.reserve<95,"Reserve must be below 95%")
          elseif page==5 then
            local side=c.dumpSide
            assert(validSide(side) and not peripheral.hasType(side,"modem"),"Select dump side")
            assert(side~=c.waterSide and not (laser and side==c.laser or dt and side==c.dt),"Use separate sides")
            assert(c.waterHigh<=c.dumpStop and c.dumpStop<c.dumpStart and c.dumpStart<=100,"Need fill stop <= dump stop < open <= 100")
          end
          nextPage(1)
        end
      end)
      if not ok then
        msg=tostring(err):gsub("^.-:%d+: *","")
        if msg=="Terminated" then error(msg,0) end
      elseif saved then clearUI();enableBoot();print("Saved DISARMED. Run rtu test, then rtu arm.");return end
    end
  end
end
local function send(c,p)
  requireEnder(c.modem)
  p.version=1
  p.system,p.unit=c.system,c.unit
  local s=textutils.serialize(p,{compact=true})
  local packet={body=s,mac=hmac(c.key,s)}
  return pcall(function()
    if not peripheral.call(c.modem,"isOpen",c.channel) then peripheral.call(c.modem,"open",c.channel) end
    peripheral.call(c.modem,"transmit",c.channel,c.channel,packet)
  end)
end
local function receive(c,side,ch,msg)
  if side~=c.modem or ch~=c.channel or type(msg)~="table" or type(msg.body)~="string" or #msg.body>2048 or type(msg.mac)~="string" then return end
  if not checkMAC(hmac(c.key,msg.body),msg.mac) then return end
  local p=textutils.unserialize(msg.body)
  if type(p)=="table" and p.version==1 and p.system==c.system and p.unit==c.unit then return p end
end
local function screen(lines)
  term.setBackgroundColor(colors.black)
  term.clear()
  for i,s in ipairs(lines) do
    term.setCursorPos(1,i)
    term.setTextColor(i==1 and colors.cyan or colors.white)
    term.write(s)
  end
end
local function display(c,s,remote)
  local lines={"FUSION 0.0.1 / "..c.system.."  /  "..c.unit,""}
  local function add(line) lines[#lines+1]=line end
  if s.amp then
    add(s.ampJ and ("Laser    %7.1f / %.1f MJ"):format(s.ampJ/1e6,s.ampMaxJ/1e6) or "Laser    --")
  end
  if s.cube then
    add(s.cubeJ and ("Battery  %5.1f%%   %.1f MJ"):format(100*s.cubeJ/s.cubeMaxJ,s.cubeJ/1e6) or "Battery  --")
  end
  if not s.tank and (s.amp or s.cube) then add("") end
  add("RTU      "..(s.armed and "ARMED" or "DISARMED"))
  if s.laserSide then
    add("Charger  "..s.state)
    add("Control  "..s.control)
  elseif s.state=="SENSOR FAULT" then
    add("Alarm    SENSOR FAULT")
  end
  if s.dtSide then add("D-T      "..s.dt) end
  if s.tank then
    local level=s.waterPct and ("%.1f%%"):format(s.waterPct) or "--"
    add("Water    "..level.."  "..(s.dumpOpen and "DUMPING" or s.waterOpen and "FILLING" or "CLOSED").."  "..s.waterAlarm)
  end
  add("Link     "..s.link)
  add("")
  local controls={}
  if s.laserSide then table.insert(controls,"H hold  A auto") end
  if s.dtSide then table.insert(controls,"Shift+O open D-T  C close") end
  add(remote and (#controls>0 and table.concat(controls,"  ") or "Monitoring only") or "Ctrl+T to stop")
  screen(lines)
end
-- Local manual command only. The amplifier has no single-shot API.
local function ampCall(c,method,...)
  return peripheral.call(c.wired,"callRemote",c.amp,method,...)
end
local function fireCheck(c,s)
  if not c.armed then return "Disarmed" end
  if not s.ampJ then return "Sensor fault" end
  if s.laserEnable or s.ampJ<c.high*1e6 then return "Below charge target" end
  if s.ampJ<1000000000 then return "Need at least 1000 MJ" end
  if tostring(ampCall(c,"getRedstoneMode")):upper()~="HIGH" then return "Set amplifier redstone to HIGH" end
  if ampCall(c,"getDelay")~=0 then return "Set amplifier delay to 0" end
  local lo,hi=ampCall(c,"getMinThreshold"),ampCall(c,"getMaxThreshold")
  if lo<1000000000 or lo>s.ampJ then return "Check min threshold (1000 MJ or more)" end
  if hi<c.high*1e6 or hi<1000000000 or s.ampJ-hi>=lo then return "Raise amplifier max threshold" end
end
local function firePanel(confirm,note)
  local function button(x,label,color)
    term.setCursorPos(x,14)
    term.setBackgroundColor(color)
    term.setTextColor(colors.white)
    term.write(label)
  end
  if confirm then
    button(2,"[ CANCEL ]",colors.gray)
    button(22,"[ CONFIRM FIRE ]",colors.red)
  else
    button(2,"[ FIRE ]",colors.red)
  end
  term.setBackgroundColor(colors.black)
  term.setCursorPos(2,16)
  term.setTextColor(colors.yellow)
  term.write(confirm and "Check fuel, Hohlraum and beam. 8s to confirm." or note)
  term.setTextColor(colors.white)
end
local function run(c)
  local boot=tostring(os.epoch("utc")).."-"..os.getComputerID()
  local seq,challenge,expires=0,nil,0
  local fill,dump=false,false
  local charge,blocked,off=false,false,fs.exists("/fusion-hold")
  local lease,lastMain=0,-100
  local s,link={},false
  local confirm,notice=nil,"Manual firing via wired modem"
  local function draw()
    display(c,s)
    if c.laser then firePanel(confirm,notice) end
  end
  local function update()
    requireEnder(c.modem)
    local ok,v=pcall(sample,c)
    local now=os.clock()
    s=ok and v or {}
    s.control=off and "HOLD" or "AUTO"
    if not ok or not c.armed or off or not c.laser then
      charge=false
      if not ok or not c.armed then lease=0 end
      s.state=not ok and "SENSOR FAULT" or not c.armed and "DISARMED" or not c.laser and "DISABLED" or "HELD"
    else
      local pct=c.cube and 100*s.cubeJ/s.cubeMaxJ or 100
      blocked=c.reserve>0 and (pct<=c.reserve or (blocked and pct<c.reserve+5))
      if blocked or s.ampJ>=c.high*1e6 then charge=false
      elseif s.ampJ<c.low*1e6 then charge=true end
      s.state=blocked and "BATTERY RESERVE" or charge and "CHARGING" or s.ampJ>=c.high*1e6 and "AT TARGET" or "STANDBY"
    end
    local dt=c.dt~=nil and c.armed and now<lease and link and ok
    if c.tank then
      local valid,pct=pcall(waterLevel,c)
      if not valid or not c.armed then fill=false
      elseif pct<c.waterLow then fill=true
      elseif pct>=c.waterHigh then fill=false end
      if c.dumpSide then
        if not valid or not c.armed or pct<=c.dumpStop then dump=false
        elseif pct>=c.dumpStart then dump=true end
        if dump then fill=false end
        s.dumpOpen,s.dumpStart,s.dumpStop=dump,c.dumpStart,c.dumpStop
      end
      s.tank,s.waterPct,s.waterOpen=c.tank,valid and pct or nil,fill
      s.waterLow,s.waterHigh=c.waterLow,c.waterHigh
      s.waterAlarm=not valid and "SENSOR FAULT" or pct<=10 and "LOW" or pct>=90 and "HIGH" or ""
    end
    outputs(c,charge,dt,fill,dump)
    s.laserEnable=charge
    s.dt=not c.dt and "DISABLED" or dt and "OPEN REQUEST" or "CLOSE REQUEST"
    s.link=not link and "NO MODEM" or now-lastMain<7 and "ONLINE" or "LOCAL ONLY"
    s.armed,s.lowMJ,s.highMJ,s.reservePct=c.armed,c.low,c.high,c.reserve
    s.amp,s.cube=c.amp,c.cube
    s.laserSide,s.dtSide=c.laser,c.dt
    s.laserInverted,s.dtInverted=c.laserInvert==true,c.dtInvert==true
  end
  local function fireClick(x)
    local second=confirm and x>=22 and x<=37
    if confirm and x>=2 and x<=11 then
      confirm,notice=nil,"Cancelled"
      return
    end
    if not second and (confirm or x<2 or x>9) then return end
    update()
    local ok,reason=pcall(fireCheck,c,s)
    if not ok or reason then
      confirm,notice=nil,ok and reason or "Check wired modem and amplifier access"
      return
    end
    if not second then confirm=os.clock()+8;return end
    local deadline=confirm
    confirm=nil
    if os.clock()>=deadline then notice="Confirmation expired";return end
    local before=s.ampJ
    local fired,err=pcall(function()
      ampCall(c,"setRedstoneMode","DISABLED")
      sleep(0.1)
    end)
    -- Always try to restore, even after a disconnect or Ctrl+T.
    local restored=pcall(function()
      ampCall(c,"setRedstoneMode","HIGH")
      assert(tostring(ampCall(c,"getRedstoneMode")):upper()=="HIGH")
    end)
    if not restored then
      error("Verify amplifier HIGH manually before restart.",0)
    end
    if not fired and tostring(err):find("Terminated",1,true) then error("Terminated",0) end
    update()
    if not fired then notice="Command failed. Check Public security."
    elseif not s.ampJ then notice="Shot unverified. Check amplifier."
    elseif before-s.ampJ>=1000000000 then notice="Discharge detected. Check reactor ignition."
    else notice="No full discharge detected. Check amplifier." end
  end
  local function heartbeat()
    seq=seq+1
    challenge=boot.."-"..seq
    expires=os.clock()+2.5
    link=send(c,{kind="status",token=challenge,id=os.getComputerID(),data=s})
    if not link then lease=0 end
  end
  update()
  heartbeat()
  draw()
  local nextBeat=os.clock()+2
  local timer=os.startTimer(0.5)
  while true do
    local ev,side,ch,reply,msg=os.pullEventRaw()
    if ev=="terminate" then return end
    if ev=="peripheral_detach" and side==c.modem then
      error("Ender Modem disconnected. Reconnect and restart.",0)
    end
    if ev=="timer" and side==timer then
      update()
      if os.clock()>=nextBeat then
        heartbeat()
        nextBeat=os.clock()+2
      end
      if confirm and (os.clock()>=confirm or not s.ampJ or s.ampJ<c.high*1e6) then
        confirm,notice=nil,"Confirmation expired or charge lost"
      end
      draw()
      timer=os.startTimer(0.5)
    elseif ev=="mouse_click" and side==1 and reply==14 and c.laser then
      fireClick(ch)
      draw()
    elseif ev=="peripheral_detach" then
      confirm,notice=nil,"Device disconnected. Check wiring."
      update()
      draw()
    elseif ev=="modem_message" then
      local p=receive(c,side,ch,msg)
      if p and p.kind=="command" and challenge and p.token==challenge and os.clock()<expires then
        challenge=nil
        lastMain=os.clock()
        local result="OK"
        if p.op=="hold" then
          off=true
          writefile("/fusion-hold","1")
        elseif p.op=="auto" then
          off=false
          if fs.exists("/fusion-hold") then fs.delete("/fusion-hold") end
        elseif p.op=="close" then lease=0
        elseif p.op=="open" then
          if c.armed and c.dt and link and p.confirm=="DT" and p.renew==true then lease=os.clock()+6
          else result="DENIED" end
        elseif p.op~="ping" then result="UNKNOWN" end
        update()
        if p.op=="open" and s.dt~="OPEN REQUEST" then result="DENIED" end
        send(c,{kind="ack",token=p.token,op=p.op,result=result,data=s})
      end
    end
  end
end
local function main()
  local c=common()
  peripheral.call(c.modem,"open",c.channel)
  local pending,dt,token,ack=nil,false,nil,"Waiting for RTU"
  local laserSide,dtSide
  local watchdog=os.startTimer(7)
  screen({"FUSION / COMMISSIONING","Waiting for authenticated heartbeat..."})
  while true do
    local ev,side,ch,reply,msg=os.pullEventRaw()
    if ev=="terminate" then return end
    if ev=="peripheral_detach" and side==c.modem then
      error("Ender Modem disconnected. Reconnect and restart.",0)
    end
    if ev=="timer" and side==watchdog then
      pending,dt,token=nil,false,nil
      laserSide,dtSide=nil,nil
      screen({"RTU OFFLINE","Check modem and pairing."})
    elseif ev=="char" then
      if laserSide and side=="h" then pending="hold"
      elseif laserSide and side=="a" then pending="auto"
      elseif dtSide and side=="O" then dt=true
      elseif dtSide and side=="c" then dt=false; pending="close" end
    elseif ev=="modem_message" then
      local p=receive(c,side,ch,msg)
      if p and p.kind=="status" and type(p.data)=="table" then
        os.cancelTimer(watchdog)
        watchdog=os.startTimer(7)
        token=p.token
        laserSide,dtSide=p.data.laserSide,p.data.dtSide
        if not dtSide then
          dt=false
          if pending=="close" then pending=nil end
        end
        if not laserSide and (pending=="hold" or pending=="auto") then pending=nil end
        local op=pending or (dt and "open" or "ping")
        pending=nil
        send(c,{kind="command",token=token,op=op,confirm=dt and "DT" or nil,renew=dt})
        display(c,p.data,true)
      elseif p and p.kind=="ack" and p.token==token then
        if p.result~="OK" then dt=false end
        ack=p.op.." "..p.result
        display(c,p.data,true)
        term.setCursorPos(1,13)
        term.write("Last response  "..ack)
      end
    end
  end
end
local function stop(c)
  if c.dumpSide then pcall(redstone.setOutput,c.dumpSide,c.dumpInvert==true) end
  if c.tank then pcall(redstone.setOutput,c.waterSide,c.waterInvert==true) end
  if c.laser then pcall(redstone.setOutput,c.laser,c.laserInvert==true) end
  if c.dt then pcall(redstone.setOutput,c.dt,c.dtInvert==true) end
end
local active
local function dispatch()
  if mode=="main" then return main() end
  if mode=="scan" then
    local found=modems()
    print("Wireless (verify Ender): "..table.concat(found.wireless,", "))
    for _,side in ipairs(found.wired) do
      print("Wired equipment on "..side)
      print(textutils.serialize(devices(side)))
    end
    if #found.wired==0 then print("No wired equipment modem.") end
    if #found.wireless==0 then print("Ender Modem missing.") end
    return
  end
  if mode=="selftest" then
    assert(hmac(string.rep(string.char(11),20),"Hi There")=="b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7")
    print("HMAC test passed")
    return
  end
  if mode=="setup" then
    local old
    if fs.exists(cfgfile) then
      old=textutils.unserialize(readfile(cfgfile))
      if type(old)=="table" then stop(old) end
    end
    setup(type(old)=="table" and old or nil)
    return
  end
  if not fs.exists(cfgfile) then
    print("RTU not configured. Run rtu setup to begin.")
    return
  end
  local c=textutils.unserialize(readfile(cfgfile))
  if type(c)~="table" then
    print("Cannot read RTU settings. Run rtu setup again.")
    return
  end
  stop(c)
  validate(c)
  if mode=="autostart" then enableBoot();return end
  if mode~="disarm" then
    assert((not (c.amp or c.cube or c.tank) or validSide(c.wired)) and validSide(c.modem) and c.wired~=c.modem,
      "Modem settings changed. Run rtu setup again.")
    requireEnder(c.modem)
  end
  if mode=="test" then
    print("Outputs set to stop. Check wiring.")
    print("Wired "..(c.wired or "none").." / Ender "..c.modem)
    if c.amp then print("Amplifier "..c.amp) end
    if c.cube then print("Cube "..c.cube) end
    if c.tank then
      if c.dumpSide then print("Dump "..c.dumpSide.." OFF = "..(c.dumpInvert and "HIGH" or "LOW")) end
      print("Top-up "..c.waterSide.." OFF = "..(c.waterInvert and "HIGH" or "LOW"))
      print(("%s %.1f%%"):format(c.tank,waterLevel(c)))
    end
    print(textutils.serialize(sample(c)))
    if c.laser then print("Laser "..c.laser.." OFF = "..(c.laserInvert and "HIGH" or "LOW")) end
    if c.dt then print("D-T "..c.dt.." OFF = "..(c.dtInvert and "HIGH" or "LOW")) end
    return
  end
  if mode=="arm" or mode=="disarm" then
    if mode=="arm" then
      sample(c)
      if c.tank then waterLevel(c) end
      print("Verify configured OFF levels with rtu test.")
      if c.laser then print("Amplifier: HIGH, no redstone input.") end
      assert(ask("Type ARM to confirm")=="ARM","Cancelled")
    end
    c.armed=mode=="arm"
    writefile(cfgfile,textutils.serialize(c))
    print(c.armed and "Armed. Run rtu to start." or "Disarmed.")
    return
  end
  assert(not mode or mode=="run","Use setup, autostart, scan, test, arm, disarm, run, main or selftest")
  active=c
  run(c)
end

local ok,why=pcall(dispatch)
if active then stop(active) end
if not ok then
  local reason=tostring(why):gsub("^.-:%d+: *",""):match("^[^%c]*")
  if reason=="Terminated" or reason=="Cancelled" then
    print("Cancelled.")
  else
    print("RTU - "..(reason~="" and reason or "Operation failed."))
  end
elseif active then
  print("Stopped. Configured OFF levels applied.")
end
