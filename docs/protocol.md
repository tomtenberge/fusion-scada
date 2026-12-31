# Fusion SCADA / Main computer protocol v1

[Project overview](../README.md) | [RTU guide](rtu.md)


[`rtu.lua`](../rtu.lua) contains working send, receive and main functions. Use one unique system/unit pair per RTU. The transport is a dedicated Ender Modem with identical transmit and reply channel, default 42420. Use a separate channel per busy network if needed.

Each message is a table with body (the exact compact textutils.serialize string of the payload) and mac (lowercase hexadecimal HMAC-SHA256 of body). The HMAC key is the lowercase hexadecimal HMAC-SHA256 of 'fusion-rtu/v1/' followed by system, slash, unit, keyed with the passphrase. Use the exact transmitted bytes before parsing. Authentication does not encrypt telemetry. Use high entropy passphrases. Anyone with the key can send commands.

Payloads share version=1, system and unit. The RTU broadcasts kind='status', id, token, data every two game seconds. Respond with kind='command', the current token and one op from ping, hold, auto, close or open. Only open also requires renew=true and confirm='DT'. Only one command per token is accepted. A token expires at the next heartbeat or 2.5 seconds, whichever comes first. The RTU replies kind='ack', token, op, result and data. A repeating ping establishes the return heartbeat. The main should mark the unit offline after seven seconds without valid status.

Data fields are amp, cube, ampJ, ampMaxJ, cubeJ, cubeMaxJ, state, control, link, armed, laserEnable, dt, lowMJ, highMJ, reservePct. Energy values are omitted on sensor failure. Output flags report commands, not measured physical flow. Use only one controlling main per unit.

Disabled sensors omit their energy fields. Optional laserSide and dtSide identify enabled outputs. laserInverted and dtInverted report whether HIGH blocks flow. Commands use logical enable values regardless of wiring.

Coolant management adds tank ID `tank`, percentage `waterPct` (absent on fault), requested inlet state `waterOpen`, thresholds `waterLow` and `waterHigh`, and `waterAlarm` (empty, LOW, HIGH or SENSOR FAULT). Control is local and independent of charger hold and D-T leases.

With overflow control enabled, status includes `dumpOpen` (requested state), `dumpStart` and `dumpStop` (percentages). The RTU controls the dump locally.
