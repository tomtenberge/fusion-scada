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
local oldread=read
read=function() error('Terminated',0) end
exec('setup')
assert(lastPrint=='Cancelled.')
read=oldread
exec('selftest')
for _,mode in ipairs({'setup','main'}) do
  config()
  answers[5]='test0'
  exec(mode)
  assert(lastPrint:find('at least 6 characters') and not lastPrint:find(':%d+:'))
end
config();exec('setup'); exec('test')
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
exec(); assert(not _G.outputs.back)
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
config()
answers[1]='n'
exec('setup')
assert(lastPrint:find('Ender Modem required'))
""")
print('PASS: wired isolation, radio removal, missing Ender Modem, disarm offline and confirmation')

lua.execute("""
answers={'y','Island','R1','','test01','top','left','BACK','back','bad','none','','',''}
exec('setup')
local cfg=textutils.unserialize(disk['/fusion-rtu.cfg'])
assert(lastPrint:find('Saved DISARMED') and cfg.laser=='back' and cfg.dt==nil)
assert(#answers==0)
""")
print('PASS: non-modem on back, reserved and duplicate sides retry, optional D-T disabled')
