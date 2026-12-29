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
  local r={amp={},cube={}}
  for _,n in ipairs(peripheral.call(side,"getNamesRemote")) do
    local m={}
    for _,v in ipairs(peripheral.call(side,"getMethodsRemote",n) or {}) do m[v]=true end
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
  assert(validSide(c.laser) and (not c.dt or validSide(c.dt)),"Invalid output side")
  assert(c.laser~=c.dt and c.modem~=c.laser and c.modem~=c.dt and c.wired~=c.laser and (not c.dt or c.wired~=c.dt),"Use distinct sides")
  assert(c.low and c.high and c.low>0 and c.low<c.high,"Bad charge thresholds")
  assert(c.reserve and c.reserve>=0 and c.reserve<95,"Invalid reserve")
end
local function outputSide(c,optional)
  local choices={}
  for _,side in ipairs(sides) do
    if side~=c.modem and side~=c.wired and side~=c.laser and not peripheral.hasType(side,"modem") then
      table.insert(choices,side)
    end
  end
  if optional then table.insert(choices,"none") end
  assert(#choices>0,"No redstone side available. Move a modem.")
  local default=optional and "none" or "back"
  if not optional then
    default=choices[1]
    for _,v in ipairs(choices) do if v=="back" then default=v end end
  end
  while true do
    print("Choices: "..table.concat(choices,", "))
    local side=ask(optional and "D-T enable side" or "Laser enable side",default):lower()
    for _,v in ipairs(choices) do if v==side then return side end end
    print("Invalid or reserved side. Try again.")
  end
end
local function setup()
  local c=common()
  local wired=modems().wired
  assert(#wired>0,"Wired modem missing. Connect the local equipment network.")
  c.wired=choose("Local equipment modem",wired)
  local dev=devices(c.wired)
  c.amp=choose("Laser Amplifier",dev.amp)
  c.cube=choose("Energy Cube",dev.cube)
  print("HIGH always means permit. Use external inverters.")
  c.laser=outputSide(c,false)
  local dt=outputSide(c,true)
  if dt~="none" then c.dt=dt end
  c.low=tonumber(ask("Start charging below MJ","1200"))
  c.high=tonumber(ask("Stop at MJ","1250"))
  c.reserve=tonumber(ask("Cube reserve % (0 disables)","20"))
  c.armed=false
  validate(c)
  writefile(cfgfile,textutils.serialize(c))
  print("Saved DISARMED. Run rtu test, then rtu arm.")
end
local function outputs(c,l,d)
  redstone.setOutput(c.laser,l)
  if c.dt then redstone.setOutput(c.dt,d) end
end
local function sample(c)
  assert(modemType(c.wired)=="wired","Local wired modem missing. Check "..c.wired..".")
  local function value(n,m)
    local x=peripheral.call(c.wired,"callRemote",n,m)
    assert(type(x)=="number" and x>=0 and x<1e18,"Bad energy reading")
    return x
  end
  local a,am=value(c.amp,"getEnergy"),value(c.amp,"getMaxEnergy")
  local b,bm=value(c.cube,"getEnergy"),value(c.cube,"getMaxEnergy")
  assert(am>=c.high*1e6 and bm>0 and a<=am and b<=bm,"Check capacity and units")
  return {ampJ=a,ampMaxJ=am,cubeJ=b,cubeMaxJ=bm}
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
local function display(c,s,footer)
  local a=s.ampJ and ("Laser    %7.1f / %.1f MJ"):format(s.ampJ/1e6,s.ampMaxJ/1e6) or "Laser    --"
  local b=s.cubeJ and ("Battery  %5.1f%%   %.1f MJ"):format(100*s.cubeJ/s.cubeMaxJ,s.cubeJ/1e6) or "Battery  --"
  screen({"FUSION 0.0.1 / "..c.system.."  /  "..c.unit,"",a,b,"",
    "Charger  "..s.state,"D-T      "..s.dt,"Control  "..s.control,"Link     "..s.link,"",footer})
end
local function run(c)
  local boot=tostring(os.epoch("utc")).."-"..os.getComputerID()
  local seq,challenge,expires=0,nil,0
  local charge,blocked,off=false,false,fs.exists("/fusion-hold")
  local lease,lastMain=0,-100
  local s,link={},false
  local function update()
    requireEnder(c.modem)
    local ok,v=pcall(sample,c)
    local now=os.clock()
    s=ok and v or {}
    s.control=off and "HOLD" or "AUTO"
    if not ok or not c.armed or off then
      charge=false
      if not ok or not c.armed then lease=0 end
      s.state=not ok and "SENSOR FAULT" or not c.armed and "DISARMED" or "HELD"
    else
      local pct=100*s.cubeJ/s.cubeMaxJ
      blocked=c.reserve>0 and (pct<=c.reserve or (blocked and pct<c.reserve+5))
      if blocked or s.ampJ>=c.high*1e6 then charge=false
      elseif s.ampJ<c.low*1e6 then charge=true end
      s.state=blocked and "BATTERY RESERVE" or charge and "CHARGING" or s.ampJ>=c.high*1e6 and "AT TARGET" or "STANDBY"
    end
    local dt=c.dt~=nil and c.armed and now<lease and link and ok
    outputs(c,charge,dt)
    s.laserEnable=charge
    s.dt=not c.dt and "DISABLED" or dt and "OPEN REQUEST" or "CLOSE REQUEST"
    s.link=not link and "NO MODEM" or now-lastMain<7 and "ONLINE" or "LOCAL ONLY"
    s.armed,s.lowMJ,s.highMJ,s.reservePct=c.armed,c.low,c.high,c.reserve
    s.amp,s.cube=c.amp,c.cube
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
      display(c,s,"Ctrl+T to stop and release both outputs")
      timer=os.startTimer(0.5)
    elseif ev=="peripheral_detach" then
      update()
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
      screen({"RTU OFFLINE","D-T renewal stopped. Check modem and pairing."})
    elseif ev=="char" then
      if side=="h" then pending="hold"
      elseif side=="a" then pending="auto"
      elseif side=="O" then dt=true
      elseif side=="c" then dt=false; pending="close" end
    elseif ev=="modem_message" then
      local p=receive(c,side,ch,msg)
      if p and p.kind=="status" and type(p.data)=="table" then
        os.cancelTimer(watchdog)
        watchdog=os.startTimer(7)
        token=p.token
        local op=pending or (dt and "open" or "ping")
        pending=nil
        send(c,{kind="command",token=token,op=op,confirm=dt and "DT" or nil,renew=dt})
        display(c,p.data,"H hold  A auto  Shift+O open D-T  C close")
      elseif p and p.kind=="ack" and p.token==token then
        if p.result~="OK" then dt=false end
        ack=p.op.." "..p.result
        display(c,p.data,"H hold  A auto  Shift+O open D-T  C close")
        term.setCursorPos(1,13)
        term.write("Last response  "..ack)
      end
    end
  end
end
local function stop(c)
  pcall(redstone.setOutput,c.laser,false)
  if c.dt then pcall(redstone.setOutput,c.dt,false) end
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
    if fs.exists(cfgfile) then
      local old=textutils.unserialize(readfile(cfgfile))
      if type(old)=="table" then stop(old) end
    end
    setup()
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
  if mode~="disarm" then
    assert(validSide(c.wired) and validSide(c.modem) and c.wired~=c.modem,
      "Modem settings changed. Run rtu setup again.")
    requireEnder(c.modem)
  end
  if mode=="test" then
    print("Outputs OFF. Read-only peripheral check.")
    print("Wired "..c.wired.." / Ender "..c.modem)
    print("Amplifier "..c.amp)
    print("Cube "..c.cube)
    print(textutils.serialize(sample(c)))
    print("Laser "..c.laser.." / D-T "..(c.dt or "none"))
    return
  end
  if mode=="arm" or mode=="disarm" then
    if mode=="arm" then
      sample(c)
      print("Verify LOW cuts laser power and closes D-T.")
      print("Keep amplifier firing separately inhibited.")
      assert(ask("Type ARM to confirm")=="ARM","Cancelled")
    end
    c.armed=mode=="arm"
    writefile(cfgfile,textutils.serialize(c))
    print(c.armed and "Armed. Run rtu to start." or "Disarmed.")
    return
  end
  assert(not mode or mode=="run","Use setup, scan, test, arm, disarm, run, main or selftest")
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
  print("Stopped. Output permits released.")
end
