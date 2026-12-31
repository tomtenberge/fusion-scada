# Fusion SCADA / Reactor RTU

[Project overview](../README.md) | [Network protocol](protocol.md)

One Advanced Computer per reactor. No monitor, server install, or extra Lua library required. The same file provides a commissioning client on a second computer. Use one client per unit during commissioning. This protocol is independent of CC-Mek-SCADA.

## Install on the Advanced Computer

From the CraftOS shell, run these commands one at a time. HTTP must be enabled and raw.githubusercontent.com reachable.

~~~sh
cd /
wget https://raw.githubusercontent.com/tomtenberge/fusion-scada/main/rtu.lua rtu.lua
rtu selftest
rtu scan
rtu setup
rtu test
~~~

The RTU starts disarmed. Read the wiring and commissioning sections before arming. The same file on a second computer runs the commissioning client with `rtu main`. It does not fire the laser.

For a pinned download replace `main` in the URL with `v0.0.1`. The original v1.0.0 tag was a premature label, retained for old links only. The network protocol version is independent of the software version.

### Update an existing installation

Stop the RTU with Ctrl+T. Verify that both permits are off. Download to a new name so a failed download leaves the original intact. Choose a free backup name if rtu.bak already exists. Run each step only if the previous one succeeded.

~~~sh
cd /
wget https://raw.githubusercontent.com/tomtenberge/fusion-scada/main/rtu.lua candidate.lua
candidate selftest
mv rtu.lua rtu.bak
mv candidate.lua rtu.lua
rtu test
~~~

For upgrades from the single-modem build, run `rtu setup` again to record both sides, then test and arm. Otherwise the settings and arming state persist. After checking the readings and wiring, run `rtu`. Protect the local configuration file. Never upload it or paste a passphrase in an issue.

## Terminal setup

Run `rtu setup` on an Advanced Computer. Click a row to change it, or use Up, Down and Enter. Click the bottom navigation bar or press N for next, B for back, Q to cancel and S to save on Review. Click a device or side repeatedly to cycle through choices. A blank edit keeps the previous value. Changes are saved only on confirmation and always disarm the RTU.

1. Choose any combination of automatic laser charging, amplifier readings, Energy Cube readings and D-T control. Charging includes amplifier readings. Cube monitoring adds a reserve cutoff to charging. D-T control alone needs no wired equipment.
2. Enter system and reactor IDs, shared passphrase and channel. Confirm the Ender Modem. Changing either ID requires the passphrase again.
3. Choose equipment on the wired network. A single match is picked automatically. For missing devices, check sharing on the modem, then select Scan again.
4. Set separate redstone sides and polarities. The charge thresholds appear only for automatic charging. The D-T valve opens only under a renewed main-computer command. It does not follow the laser state. A fault in a monitored sensor on the same RTU still inhibits both outputs.
5. Check Review, save, then run `rtu test`. Confirm actual flow stops before arming.

## Wiring

If the flat Wired Modem will not attach to the Laser Amplifier, craft the modem by itself into the full cube variant (also named Wired Modem). Place it on a support beside the amplifier, directly touching a free face outside the laser path. Connect Networking Cable, then right-click the modem with an empty hand to share adjacent peripherals. Run `rtu scan` and check the amp list before arming. A full modem solves the mounting problem only. If discovery fails, verify peripheral sharing and check that both devices are on the selected wired network. Directly attached machines are ignored.

- Connect a wired modem to the Laser Amplifier and another to the Energy Cube. Right-click each machine modem to activate peripheral sharing. Cable them to a wired modem on the RTU. Keep the network chunk-loaded. The wired modem is reserved for local equipment. Attach a separate Ender Modem to the RTU and one to the main computer for all SCADA traffic. CC:Tweaked reports both ordinary and Ender Modems as wireless. Verify the actual block when prompted.
- Put the Energy Cube on a dedicated laser supply. Keep its input on the grid and its output isolated from other loads. The script reads the cube and does not change its settings.
- For direct wiring place a redstone-sensitive Universal Cable against the selected laser side and the final D-T Pressurized Tube against a different side. Each new output defaults to HIGH = OFF. This sends redstone to block flow and removes redstone to enable flow. No external inverter is needed. With an existing external inverter choose HIGH = ON instead. Legacy settings retain HIGH = ON until changed.
- **Physical power loss can reopen a direct line.** The computer can request HIGH on a handled stop but cannot maintain it when shut down. Keep the line isolated during installation. A physical interlock is needed if the pipe must stay closed during computer power loss.
- For a bank of lasers, gate the common feed. Stored energy in cables and lasers can keep the beam running. Minimize storage past the gate. If necessary gate each branch or change the cutoff to allow for overshoot. Never switch power to the RTU or its telemetry network with that same output.
- For manual firing, keep the amplifier isolated from incoming redstone and set its redstone control to HIGH before charging. Keep the cable control separate from the amplifier. See the manual firing procedure below.
- The D-T output only requests flow. There is no valve position feedback, ignition check, fuel sensor or reactor protection in this first module. Leave it disabled until the separate feeds and valve wiring are verified.

## Commissioning

1. Install the file as shown above. As an offline alternative, copy rtu.lua to the root of the computer using a file transfer or in-game disk.
2. Run 'rtu scan' then 'rtu setup'. Confirm the Ender Modem side, then select the wired equipment modem if multiple are present. The machine lists are automatic. If more than one matches, select by the activated peripheral name. These choices are pinned until setup is repeated. Redstone sides are relative to the computer. Choose the side facing the intended circuit. Non-modem peripherals are allowed. Modem sides and duplicate outputs are excluded.
3. Choose a shared system name, e.g. Island, and unique reactor name, e.g. R1. Use a shared passphrase of at least 6 characters on both computers. Longer, unique passphrases are recommended. Setup stores a derived key in /fusion-rtu.cfg. Protect this file like the password. Re-running setup disarms the RTU.
4. Run 'rtu test'. Confirm the readings in joules against the in-game GUIs. Expected local Laser Amplifier capacity is 5,000,000,000 J. Verify each configured OFF level actually stops the corresponding line.
5. Run 'rtu' while disarmed to test telemetry without outputs. Ctrl+T exits. On a second computer run 'rtu main' using the same file, system, reactor, channel and passphrase. Confirm the Ender Modem on the main computer. Verify ONLINE. The commissioning client does not save credentials.
6. On the RTU, stop with Ctrl+T. Run 'rtu arm', confirm ARM, then 'rtu'. Watch actual beam cessation, battery draw and final amplifier energy. To disable on future launches, stop and run 'rtu disarm'.

## Automatic startup

Saving setup installs `/startup/zz_fusion_rtu.lua` alongside existing startup files. On an already configured RTU, update `/rtu.lua` and run `rtu autostart` once. The existing armed or disarmed state is preserved. The RTU never fires the amplifier on boot. Ctrl+T exits to the shell for maintenance. To remove the managed startup entry, delete only `/startup/zz_fusion_rtu.lua`.

An existing startup program that never returns, disabled CraftOS startup, or a startup disk can prevent the hook from running. Avoid launching the RTU twice if you already start it manually from a custom script.

## Control behavior

- Local sample every 0.5 game seconds. AUTO starts below 1,200 MJ and stops at 1,250 MJ by default. These are stored joules divided by 1,000,000. The target is 500 MFE. Between thresholds it keeps its previous state, initially off. AT TARGET reports stored energy only.
- The default cube floor is 20 percent. Charging resumes when at least 25 percent and the amplifier needs charging. Set the floor to zero to disable. The floor is a charging constraint, not a D-T interlock.
- Loss of either energy reading drops both permits. After recovery local AUTO can resume. If the main computer stops responding but the Ender Modem is present, local charging continues. Removing the Ender Modem stops the RTU and drops both permits. Reconnect it and restart manually. No D-T permit survives a restart. A local charger hold persists at /fusion-hold until AUTO is received.
- Main keys are H to hold charging, A for AUTO, Shift+O to request D-T open continuously, C to close. H only affects charging. C only affects D-T. Commands are sent on the next heartbeat, normally within two seconds. If open is desired, the client renews it until C, loss of contact or exit. Stop the client to stop renewals. A still-running client may renew after a brief RTU fault. This is not a hardwired emergency stop.
- D-T times out after six game seconds without renewal, checked on the half-second control cycle. Ctrl+T releases both outputs on the RTU. Frozen computers, stalled events or unloaded chunks cannot be relied on to run cleanup. Use a physical override or external watchdog if that matters.

## Manual firing over the wired modem

Only the local RTU running screen offers FIRE, and only with automatic laser charging configured. The commissioning client cannot issue a fire command. No additional redstone side is required.

1. With the charging line stopped, set the amplifier to Public security, redstone control HIGH, zero delay and no incoming redstone. For the default 1,250 MJ charge target use a 1,250 MJ minimum (500 MFE) and a maximum at least as large as the stored energy. The maximum setting governs how much can be discharged. The RTU leaves both thresholds alone.
2. Check the beam path, reactor fuel and filled Hohlraum yourself. The RTU cannot verify those conditions. Test with the reactor and beam path under observation.
3. Arm and run the RTU. Click FIRE and then CONFIRM FIRE within eight seconds. Clicking CANCEL or waiting cancels. Charge, mode and thresholds are checked again at confirmation.
4. The RTU briefly changes amplifier redstone mode to DISABLED (ignore redstone) for 0.1 seconds and restores HIGH. It checks for a drop of at least 1 GJ. This indicates discharge, not confirmed ignition. Check the reactor itself.

This is a timed mode change, not an atomic single-shot API. A disconnect or computer shutdown during that interval can leave redstone control disabled. Stop the laser supply and verify HIGH manually before recharging if the operation is interrupted. Never feed an unrelated redstone signal into the amplifier in HIGH mode.

## Coolant management

Connect an activated wired modem on the Dynamic Valve to the RTU wired network. Fit an Ender Modem to the computer. Put a redstone-sensitive Mechanical Pipe on the selected side of the computer, on the freshwater branch only. Keep the turbine return and reactor supply independent.

In `rtu setup` select Coolant management alone or alongside the other functions. Choose the tank and a free output side. Leave inversion enabled for a direct pipe. Save, run `rtu test` and confirm HIGH actually blocks freshwater. Run `rtu arm` and then `rtu`. Give a dedicated water RTU its own unit ID.

Below 40% the inlet opens. At 60% it closes. In between, it keeps its previous state, starting closed. Both thresholds are adjustable. The display reports the requested valve state, with LOW at 10% or less and HIGH at 90% or more. Allow room for water already in transit.

The loop runs locally without a main heartbeat. Invalid tank readings close the inlet and raise SENSOR FAULT. Removing the Ender Modem stops the RTU. A powered-off computer can release HIGH and reopen a direct pipe.

### Optional overflow dump

Enable Overflow dump in Functions to add a separate drain to Coolant management. Use a dedicated tank valve and a redstone-sensitive extraction pipe leading to a fluid sink. Keep this branch separate from the supply and return. Choose its side and polarity on the Overflow dump page. Verify both pipes stop with `rtu test` before connecting the sink.

The dump opens at 90% and closes at 70% by default. Set the dump stop at or above the top-up cutoff. Only one branch can be requested open at a time. A sensor fault requests both closed. After recovery the dump stays closed until the opening threshold is reached again.

Limit extraction so the tank cannot empty between half-second polls. Direct HIGH = OFF wiring can drain the tank if computer power is lost. For shutdown protection use an external inverter on the dump and choose HIGH = ON in setup so a missing computer signal blocks extraction.
