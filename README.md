# Fusion SCADA | RTU v0.0.1 (experimental)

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

The settings and arming state persist. After checking the readings and wiring, run `rtu`. Protect the local configuration file. Never upload it or paste a passphrase in an issue.

## Wiring

If the flat Wired Modem will not attach to the Laser Amplifier, craft the modem by itself into the full cube variant (also named Wired Modem). Place it on a support beside the amplifier, directly touching a free face outside the laser path. Connect Networking Cable, then right-click the modem with an empty hand to share adjacent peripherals. Run `rtu scan` and check the amp list before arming. A full modem solves the mounting problem only. If discovery still fails, put the RTU directly against a free face of the amplifier and scan again. Keep another side for a network modem.

- Connect a wired modem to the Laser Amplifier and another to the Energy Cube. Right-click each machine modem to activate peripheral sharing. Cable them to a wired modem on the RTU. Keep the network chunk-loaded. The RTU can use that same modem or a separate wireless modem to communicate with the main computer. The main must use a matching network.
- Put the Energy Cube on a dedicated laser supply. Keep its input on the grid and its output isolated from other loads. The script reads the cube and does not change its settings.
- Both outputs are active-high permits. From the selected computer side, power a solid block carrying a redstone torch. Use the torch to power the middle of the final redstone-sensitive Universal Cable section. With the computer OFF the torch must be ON and power transfer must stop. With the permit HIGH the torch turns off and power can flow. Use a separate inverter on the final D-T Pressurized Tube if enabled. Keep the circuits isolated. An ordinary torch inverter needs time to switch.
- For a bank of lasers, gate the common feed. Stored energy in cables and lasers can keep the beam running. Minimize storage past the gate. If necessary gate each branch or change the cutoff to allow for overshoot. Never switch power to the RTU or its telemetry network with that same output.
- Leave the amplifier's own firing control independently inhibited. Set it to require a separate redstone signal and keep that line LOW. Do not let the torch or cable control power the amplifier. The program does not change fire thresholds or fire the laser. Test with the beam path isolated from the reactor.
- The D-T output only requests flow. There is no valve position feedback, ignition check, fuel sensor or reactor protection in this first module. Leave it disabled until the separate feeds and valve wiring are verified.

## Commissioning

1. Install the file as shown above. As an offline alternative, copy rtu.lua to the root of the computer using a file transfer or in-game disk.
2. Run 'rtu scan' then 'rtu setup'. Select the modem attached to this computer for SCADA messages. The machine lists are automatic. If more than one matches, select by the activated peripheral name. These choices are pinned until setup is repeated. The two sides are relative to the computer.
3. Choose a shared system name, e.g. Island, and unique reactor name, e.g. R1. Set a long unique passphrase shared only with your control computer. Setup stores a derived key in /fusion-rtu.cfg. Protect this file like the password. Re-running setup disarms the RTU.
4. Run 'rtu test'. Confirm the readings in joules against the in-game GUIs. Expected local Laser Amplifier capacity is 5,000,000,000 J. Verify that with both permits LOW the laser feed and D-T line are shut. For manual cable testing, use a temporary lever on the inverter input, then remove it.
5. Run 'rtu' while disarmed to test telemetry without outputs. Ctrl+T exits. On a second computer run 'rtu main' using the same file, system, reactor, channel and passphrase. Choose the modem local to that computer. Verify ONLINE. The commissioning client does not save credentials.
6. On the RTU, stop with Ctrl+T. Run 'rtu arm', confirm ARM, then 'rtu'. Watch actual beam cessation, battery draw and final amplifier energy. To disable on future launches, stop and run 'rtu disarm'. To run at boot add the following line to startup.lua without overwriting existing startup code.

    shell.run("/rtu.lua")

## Control behavior

- Local sample every 0.5 game seconds. AUTO starts below 1,200 MJ and stops at 1,250 MJ by default. These are stored joules divided by 1,000,000. The target is 500 MFE. Between thresholds it keeps its previous state, initially off. AT TARGET reports stored energy only.
- The default cube floor is 20 percent. Charging resumes when at least 25 percent and the amplifier needs charging. Set the floor to zero to disable. The floor is a charging constraint, not a D-T interlock.
- Loss of either energy reading drops both permits. After recovery local AUTO can resume. Loss of main communications leaves local charging active. No D-T permit survives a restart. A local charger hold persists at /fusion-hold until AUTO is received.
- Main keys are H to hold charging, A for AUTO, Shift+O to request D-T open continuously, C to close. H only affects charging. C only affects D-T. Commands are sent on the next heartbeat, normally within two seconds. If open is desired, the client renews it until C, loss of contact or exit. Stop the client to stop renewals. A still-running client may renew after a brief RTU fault. This is not a hardwired emergency stop.
- D-T times out after six game seconds without renewal, checked on the half-second control cycle. Ctrl+T releases both outputs on the RTU. Frozen computers, stalled events or unloaded chunks cannot be relied on to run cleanup. Use a physical override or external watchdog if that matters.

## Main computer protocol v1

The same file contains working send, receive and main functions. Use one unique system/unit pair per RTU. The transport is a CC modem with identical transmit and reply channel, default 42420. Use a separate channel per busy network if needed.

Each message is a table with body (the exact compact textutils.serialize string of the payload) and mac (lowercase hexadecimal HMAC-SHA256 of body). The HMAC key is the lowercase hexadecimal HMAC-SHA256 of 'fusion-rtu/v1/' followed by system, slash, unit, keyed with the passphrase. Use the exact transmitted bytes before parsing. Authentication does not encrypt telemetry. Use high entropy passphrases. Anyone with the key can send commands.

Payloads share version=1, system and unit. The RTU broadcasts kind='status', id, token, data every two game seconds. Respond with kind='command', the current token and one op from ping, hold, auto, close or open. Only open also requires renew=true and confirm='DT'. Only one command per token is accepted. A token expires at the next heartbeat or 2.5 seconds, whichever comes first. The RTU replies kind='ack', token, op, result and data. A repeating ping establishes the return heartbeat. The main should mark the unit offline after seven seconds without valid status.

Data fields are amp, cube, ampJ, ampMaxJ, cubeJ, cubeMaxJ, state, control, link, armed, laserEnable, dt, lowMJ, highMJ, reservePct. Energy values are omitted on sensor failure. Output flags report commands, not measured physical flow. Use only one controlling main per unit.


## Development tests

Run from the repository root with Python and the Lua 5.2 runtime provided by Lupa.

~~~sh
python -m pip install lupa
python test.py
~~~

Tests use simulated CC peripherals, files, timers and modem traffic. They do not validate in-game wiring, mod compatibility, physical valve state, or actual server performance.
