# Fusion SCADA

Fusion SCADA is a monitoring and control system in development for multi-reactor Mekanism fusion plants in Minecraft. It uses CC:Tweaked computers to connect individual reactors, fuel production and energy storage to a central control room.

**v0.0.1 is an experimental project release.** The first working component is the reactor remote terminal unit (RTU), with a commissioning client for testing communication. Simulated tests pass. In-game commissioning is pending.

## Plant architecture

Each reactor has its own headless Advanced Computer. A system ID groups the installation, and a reactor ID identifies each unit. A shared passphrase authenticates messages. The RTU uses a wired modem for selected equipment and a separate Ender Modem for SCADA. Local charging continues if the main computer goes offline. Removing the Ender Modem stops the RTU and drops both output permits. Optional D-T flow requires a renewed permit.

| Component | Available now | Planned |
| --- | --- | --- |
| Reactor RTU | Amplifier and battery readings, laser charging, [confirmed manual firing](docs/rtu.md#manual-firing-over-the-wired-modem), optional D-T valve commands | Plasma monitoring, injection control and ignition interlocks |
| Central controller | Single-unit commissioning client, heartbeats and commands | Multi-reactor supervision, staging and manual overrides |
| Fuel management | D-T permit timeout | Tank levels, flow estimates and remaining runtime |
| Power management | Local battery reserve | Induction Matrix demand tracking and turbine monitoring |
| Operator interface | Computer terminal | Touchscreen dashboards, alarms, history and pocket access |

## Try the first component

On the reactor computer, download the RTU and check which peripherals it sees.

~~~sh
wget https://raw.githubusercontent.com/tomtenberge/fusion-scada/main/rtu.lua rtu.lua
rtu scan
~~~

Run `rtu setup` for the interactive on-computer menu. Select monitoring, laser charging and D-T valve control independently. New outputs default to direct Mekanism wiring (HIGH = OFF). A powered-down computer cannot hold a direct line closed.

Follow the [RTU wiring and commissioning guide](docs/rtu.md) before arming. On a second computer, the same download supports `rtu main` for single-unit testing. The full central controller is still planned.

[Network protocol](docs/protocol.md) · [Project releases](https://github.com/tomtenberge/fusion-scada/releases)

## Versioning

Release numbers apply to Fusion SCADA as a whole. Network protocol versions are independent. The early v1.0.0 tag is retained for existing links. Use v0.0.1 for the initial experimental release.

## Development tests

Run from the repository root with Python and the Lua 5.2 runtime provided by Lupa.

~~~sh
python -m pip install lupa
python test.py
~~~

Tests use simulated CC peripherals, files, timers and modem traffic. They do not validate in-game wiring, mod compatibility, physical valve state, or actual server performance.
