import os
from pathlib import Path
from lupa.lua52 import LuaRuntime
lua=LuaRuntime()
lua.execute(r"""
disk={} outputs={} packets={} events={} now=0 amp=0 cube=4096000000
function write() end
lastPrint=""
function print(s) lastPrint=tostring(s) end
function read() return table.remove(answers,1) end
function config() answers={'y','Island','R1','','test01','back','right','','',''} end
fs={exists=function(p) return disk[p]~=nil end,delete=function(p) disk[p]=nil end,open=function(p) return {write=function(s) disk[p]=s end, readAll=function() return disk[p] end,close=function() end} end}
settings={get=function(k) return k=='shell.allow_startup' end}
fs.isDir=function(p) return disk[p]==true end
fs.makeDir=function(p) disk[p]=true end
disk['/rtu.lua']='program'
disk['/startup.lua']='print("existing")'
local tab={}
textutils={serialize=function(t) table.insert(tab,t);return tostring(#tab) end,unserialize=function(s) return tab[tonumber(s)] end}
redstone={setOutput=function(n,b) outputs[n]=b end}
radio=true
peripheral={hasType=function(n,t) return t=='modem' and (n=='left' or (n=='top' and radio)) end,
 isPresent=function(n) return n=='left' or n=='top' or n=='back' end,
 call=function(n,m,chan,reply,msg)
 if m=='isWireless' then return n=='top' and radio end
 if n=='top' then
   assert(radio and (m=='transmit' or m=='isOpen' or m=='open'))
   if m=='transmit' then table.insert(packets,msg) end
   return true
 end
 assert(n=='left','equipment polling escaped wired network')
 if m=='getNamesRemote' then return {'amplifier_1','cube_1'} end
 if m=='getMethodsRemote' then
   if chan=='cube_1' then return {'getEnergy','getMaxEnergy','getChargeItem','getDischargeItem'} end
   return {'getEnergy','getMaxEnergy','getDelay','getMaxThreshold'}
 end
 assert(m=='callRemote','SCADA traffic on equipment modem')
 if chan=='cube_1' then return reply=='getEnergy' and cube or 4096000000 end
 if fail then error('missing') end
 return reply=='getEnergy' and amp or 5000000000
 end}
os={epoch=function() return now*1000 end,getComputerID=function() return 7 end,clock=function() return now end,startTimer=function() return 1 end,cancelTimer=function() end,pullEventRaw=function() return table.remove(events,1)() end}
colors={} term=setmetatable({},{__index=function() return function() end end})
function tick(t) now=t;return 'timer',1 end
function msg(m) return 'modem_message','top',42420,42420,m end
""")
src=Path('rtu.lua').read_text()
lua.execute("function exec(...)\n"+src+"\nend")
lua.execute("""
exec()
assert(lastPrint=='RTU not configured. Run rtu setup to begin.')
disk['/fusion-rtu.cfg']='invalid'
exec()
assert(lastPrint:find('Run rtu setup again'))
keys={n=1,b=2,s=3,q=4,enter=5,down=6,up=7}
term.getSize=function() return 51,19 end
local pos
local lines={}
term.clear=function() lines={} end
function visible(label)
 for _,line in pairs(lines) do if line:find(label,1,true) then return true end end
 return false
end
term.setCursorPos=function(x,y) pos=y end
term.write=function(t) lines[pos]=t end
function wizard(actions,values)
 answers=values or {}
 local index=0
 os.pullEvent=function()
   index=index+1
   local k=actions[index]
   assert(k,'Unexpected menu: '..tostring(lines[3])..' / '..tostring(lines[17]))
   if k=='cancel' then error('Terminated',0) end
   if type(k)=='string' then return 'key',keys[k] end
   return 'mouse_click',1,5,4+k
 end
 exec('setup')
 assert(index==#actions,lastPrint)
end
wizard({'cancel'})
assert(lastPrint=='Cancelled.')
exec('selftest')
config()
answers[5]='test0'
exec('main')
assert(lastPrint:find('at least 6 characters'))
wizard({1,3,4,'n',3,3,6,'n','n',1,1,1,1,2,6,6,7,'n','s'},{'test0','test01'})
assert(lastPrint:find('Saved DISARMED'),lastPrint)
local hook='/startup/zz_fusion_rtu.lua'
assert(disk[hook] and disk['/startup.lua']=='print("existing")')
local boot=assert(load(disk[hook]))
shell={run=function(path) assert(path=='/rtu.lua');exec() end}
events={function() assert(not _G.outputs.back);return 'terminate' end}
boot()
assert(visible('DISARMED'))
local saved=disk[hook]
disk[hook]='other code'
exec('autostart')
assert(disk[hook]=='other code' and lastPrint:find('conflict'))
disk[hook]=nil
exec('autostart')
assert(disk[hook]==saved)
exec('test')
events={function() assert(not _G.outputs.back);return 'terminate' end};exec()
answers={'ARM'};exec('arm')
events={
function() assert(_G.outputs.back and not _G.outputs.right);amp=1250000000;return tick(1) end,
function() assert(not _G.outputs.back);amp=1210000000;return tick(2) end,
function() assert(not _G.outputs.back);amp=1190000000;return tick(3) end,
function() assert(_G.outputs.back);cube=500000000;return tick(4) end,
function() assert(not _G.outputs.back);cube=4096000000;return tick(5) end,
function() assert(_G.outputs.back);fail=true;return tick(6) end,
function() assert(not _G.outputs.back);fail=false;return tick(7) end,
function() assert(_G.outputs.back);return 'terminate' end}
boot(); assert(not _G.outputs.back and visible('ARMED') and not visible('DISARMED'))
""")
lua.execute("function helper(...)\n"+src.split('local function dispatch()')[0]+"""
local c=textutils.unserialize(disk['/fusion-rtu.cfg'])
local old
local function cmd(op,wrong)
 local status=textutils.unserialize(packets[#packets].body)
 local key=c.key
 if wrong then c.key='wrong' end
 send(c,{kind='command',op=op,token=status.token,renew=true,confirm='DT'})
 c.key=key
 local m=table.remove(packets)
 return m
end
events={
 function() return 'modem_message','left',42420,42420,cmd('open') end,
 function() assert(not _G.outputs.right);return msg(cmd('open',true)) end,
 function() assert(not _G.outputs.right);old=cmd('open');return msg(old) end,
 function() assert(_G.outputs.right);return tick(12) end,
 function() return msg(old) end,
 function() return tick(14) end,
 function() assert(not _G.outputs.right);return msg(cmd('hold')) end,
 function() assert(not _G.outputs.back);return tick(16) end,
 function() return msg(cmd('auto')) end,
 function() assert(_G.outputs.back);return msg({body='invalid'}) end,
 function() return 'terminate' end}
exec()
assert(not _G.outputs.back and not _G.outputs.right)
end
helper()
""")
print('PASS: Lua 5.2, RFC4231 vector, setup, arming, charge deadband, battery floor, sensor failure, signed commands, wrong key, replay, D-T timeout, termination')


lua.execute("""
config()
local function status()
 for i=#packets,1,-1 do
  local body=textutils.unserialize(packets[i].body)
  if body.kind=='status' then return msg(packets[i]) end
 end
 error("no status")
end
local function last() return textutils.unserialize(packets[#packets].body).op end
events={status,function() assert(last()=='ping');return 'char','O' end,
 status,function() assert(last()=='open');return 'char','c' end,
 status,function() assert(last()=='close');return 'char','h' end,
 status,function() assert(last()=='hold');return 'char','a' end,
 status,function() assert(last()=='auto');return 'terminate' end}
exec('main')
""")
print('PASS: main client heartbeat, open, close, hold and auto requests')

lua.execute("""
amp=0
events={function() assert(_G.outputs.back); error('rtu.lua:321: simulated fault',0) end}
exec()
assert(not _G.outputs.back and not _G.outputs.right)
assert(lastPrint=='RTU - simulated fault')
""")
print('PASS: first run, malformed config recovery, setup cancellation and runtime cleanup')

lua.execute("""
events={function() assert(_G.outputs.back);radio=false;return 'peripheral_detach','top' end}
exec()
assert(lastPrint:find('Ender Modem disconnected'))
assert(not _G.outputs.back and not _G.outputs.right)
for _,mode in ipairs({'run','test','arm','setup','main'}) do
 exec(mode)
 assert(lastPrint:find('Ender Modem missing'),lastPrint)
end
exec('disarm')
assert(lastPrint=='Disarmed.')
radio=true
local file='/fusion-rtu.cfg'
local before=disk[file]
wizard({'down','enter','q'})
assert(before==disk[file])
disk[file]=nil
wizard({4,'n',3,6,'n',1,'n','b','n','s'},{'test01'})
local cfg=textutils.unserialize(disk[file])
assert(cfg.dt=='bottom' and cfg.dtInvert and not cfg.laser and not cfg.cube and not cfg.wired)
assert(_G.outputs.bottom)
answers={'ARM'};exec('arm')
events={function() assert(_G.outputs.bottom);return 'terminate' end}
exec()
assert(_G.outputs.bottom and lastPrint:find('Stopped'),lastPrint)
wizard({'n',6,'n',2,'n','s'})
cfg=textutils.unserialize(disk[file])
assert(not cfg.dtInvert and not _G.outputs.bottom and not cfg.armed)
disk[file]=nil
wizard({3,'n',3,6,'n','n','s'},{'test01'})
cfg=textutils.unserialize(disk[file])
assert(cfg.cube=='cube_1' and not cfg.laser and not cfg.amp and not cfg.dt)
disk[file]=nil
wizard({1,4,'n',3,6,'n','n',1,5,6,'n','s'},{'test01'})
cfg=textutils.unserialize(disk[file])
assert(cfg.laser=='bottom' and cfg.laserInvert and cfg.dt=='right' and not cfg.dtInvert)
assert(_G.outputs.bottom and not _G.outputs.right)
answers={'ARM'};exec('arm')
amp=0
events={function() assert(not _G.outputs.bottom and not _G.outputs.right);amp=1300000000;return tick(20) end,
 function() assert(_G.outputs.bottom and not _G.outputs.right);return 'terminate' end}
exec()
assert(lastPrint:find('Stopped'),lastPrint)
""")
print('PASS: setup navigation, cancel, D-T only, read-only cube, mixed polarity, direct cable cutoff')
lua.execute("""
disk['/fusion-rtu.cfg']=nil
wizard({4,'n',3,6,'n',1,'n','s'},{'test01'})
answers={'ARM'};exec('arm')
""")
lua.execute("function direct(...)\n"+src.split('local function dispatch()')[0]+"""
local c=textutils.unserialize(disk['/fusion-rtu.cfg'])
local function request(op)
 local status=textutils.unserialize(packets[#packets].body)
 send(c,{kind='command',op=op,token=status.token,renew=true,confirm='DT'})
 return msg(table.remove(packets))
end
events={
 function() assert(_G.outputs.bottom);return request('open') end,
 function() assert(not _G.outputs.bottom);return tick(23) end,
 function() return request('close') end,
 function() assert(_G.outputs.bottom);return 'terminate' end}
exec()
assert(lastPrint:find('Stopped'),lastPrint)
end
direct()
""")
print('PASS: independent D-T-only RTU, LOW opens and HIGH closes')

lua.execute("""
local cfg=textutils.unserialize(disk['/fusion-rtu.cfg'])
cfg.dt=nil
cfg.amp='amplifier_1'
cfg.cube='cube_1'
cfg.wired='left'
cfg.laser='back'
cfg.low,cfg.high,cfg.reserve=1200,1250,20
events={function() return tick(30) end,function() return 'terminate' end}
exec()
assert(visible('ARMED') and visible('Charger') and visible('Battery') and not visible('D-T'))
local packet=packets[#packets]
config()
events={function() return msg(packet) end,function() return 'char','O' end,
 function() return msg(packet) end,function() return 'terminate' end}
exec('main')
assert(not visible('D-T') and visible('H hold'))
assert(textutils.unserialize(packets[#packets].body).op=='ping')
cfg.laser,cfg.amp,cfg.cube,cfg.dt=nil,nil,nil,'bottom'
events={function() return tick(33) end,function() return 'terminate' end}
exec()
assert(visible('D-T') and not visible('Battery') and not visible('Laser') and not visible('Charger'))
""")
print('PASS: armed display and remote shortcuts follow enabled functions')
lua.execute("""
assert(not visible('[ FIRE ]'))
local cfg=textutils.unserialize(disk['/fusion-rtu.cfg'])
cfg.dt=nil;cfg.amp='amplifier_1';cfg.wired='left';cfg.laser='back'
cfg.low,cfg.high,cfg.reserve=1200,1250,0
local old=peripheral.call
local mode,shots='HIGH',0
peripheral.call=function(n,m,target,method,arg)
 if m=='callRemote' then
  if method=='getRedstoneMode' then return mode end
  if method=='getDelay' then return 0 end
  if method=='getMinThreshold' then return 1000000000 end
  if method=='getMaxThreshold' then return 5000000000 end
  if method=='setRedstoneMode' then mode=arg;return end
 end
 return old(n,m,target,method,arg)
end
function sleep(t)
 assert(t==0.1 and mode=='DISABLED')
 shots=shots+1
 amp=0
end
local function click() return 'mouse_click',1,5,14 end
local function confirm() return 'mouse_click',1,25,14 end
local function done() return 'terminate' end
amp=1250000000
cfg.armed=false
events={click,confirm,done}
exec()
assert(shots==0 and visible('Disarmed'))
cfg.armed=true
events={click,click,confirm,done}
exec()
assert(shots==0 and visible('Cancelled'))
events={click,function() now=now+9;return confirm() end,done}
exec()
assert(shots==0 and visible('expired'))
events={click,function() amp=10; return confirm() end,done}
exec()
assert(shots==0 and visible('Below charge'))
amp=1250000000
events={click,function() assert(visible('CONFIRM FIRE') and shots==0);return confirm() end,confirm,done}
exec()
assert(shots==1 and mode=='HIGH' and visible('Discharge detected'),lastPrint)
amp=1250000000
function sleep() error('Terminated',0) end
events={click,confirm}
exec()
assert(mode=='HIGH' and lastPrint=='Cancelled.')
""")
print('PASS: wired fire confirmation, cancel, expiry, disarmed, lost charge, single discharge and interruption')

lua.execute("""
disk['/fusion-rtu.cfg']=nil
local prev=peripheral.call
local amount,fluid,formed=0,'minecraft:water',true
peripheral.call=function(n,m,id,method,...)
 if n=='left' then
  if m=='getNamesRemote' then return {'tank_1'} end
  if m=='getMethodsRemote' then return {'getTankCapacity','getChemicalTankCapacity','getStored','isFormed'} end
  if id=='tank_1' then
   if amount==-1 then error('disconnected') end
   if method=='isFormed' then return formed end
   if method=='getStored' then return {amount=amount,name=fluid} end
   if method=='getTankCapacity' then return 100 end
  end
 end
 return prev(n,m,id,method,...)
end
wizard({5,'n',3,6,'n','n',1,'n','s'},{'test01'})
assert(lastPrint:find('Saved DISARMED'),lastPrint)
answers={'ARM'}
exec('arm')
local count=0
local function check(high,label,nextAmount,nextFluid,nextFormed)
 return function()
  assert(outputs.bottom==high and visible(label),label)
  count=count+1
  amount,fluid,formed=nextAmount,nextFluid or 'minecraft:water',nextFormed~=false
  if not nextAmount then return 'terminate' end
  return tick(now+3)
 end
end
events={check(false,'LOW',50),check(false,'FILLING',60),check(true,'CLOSED',50),
 check(true,'LOCAL ONLY',39),check(false,'FILLING',-1),check(true,'SENSOR FAULT',30,'minecraft:lava'),
 check(true,'SENSOR FAULT',20,nil,false),check(true,'SENSOR FAULT',95),check(true,'HIGH',5),check(false,'LOW')}
exec()
assert(count==10 and outputs.bottom,tostring(count)..' '..lastPrint)
disk['/fusion-rtu.cfg']=nil
amount=50
wizard({6,'n',3,6,'n','n',1,'n',1,4,'n',4,'n','s'},{'test01','50','70'})
assert(lastPrint:find('Saved DISARMED'),lastPrint)
assert(outputs.bottom and outputs.right)
answers={'ARM'}
exec('arm')
local set=redstone.setOutput
redstone.setOutput=function(side,value)
 set(side,value)
 assert(outputs.bottom or outputs.right,'Both pipes open')
end
count=0
local function step(level,state)
 return function()
  assert(visible(state) and outputs.right==(state~='DUMPING') and outputs.bottom==(state~='FILLING'),state)
  count=count+1
  if not level then return 'terminate' end
  amount=level
  return tick(now+3)
 end
end
events={step(90,'CLOSED'),step(80,'DUMPING'),step(70,'DUMPING'),step(30,'CLOSED'),
 step(99,'FILLING'),step(10,'DUMPING'),step(95,'FILLING'),step(-1,'DUMPING'),
 step(80,'SENSOR FAULT'),step(95,'CLOSED'),step(nil,'DUMPING')}
exec()
assert(count==11 and outputs.bottom and outputs.right,tostring(count)..' '..lastPrint)

""")
print('PASS: freshwater wizard, local deadband, alarms, disconnect, wrong fluid, unformed tank and cleanup')
print('PASS: overflow thresholds, interlock, sensor fault, recovery and termination')
