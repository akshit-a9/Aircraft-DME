# 04_ground_station_ip: the professor's ground station

The `groundStation` IP (`xilinx.com:user:groundStation:1.0`) as handed out in class on 2 Nov 2026.
It is **not our code** and is kept unchanged.

`06_scripts/build.tcl` adds this folder as an IP repository and places the IP in the `ATC`
hierarchy, with a VIO driving all of its inputs.

```
component.xml                     IP definition (what Vivado's IP catalog reads)
project_1.srcs/sources_1/new/     Verilog sources: groundStation.v (top), distanceModel, delayModel,
                                  replyGen, squitterGen, pulseEfficiency, demodulator, mixer, ...
project_1.srcs/sources_1/ip/      Xilinx IP configurations used inside (DDS, 2 dividers, FIFO)
src/                              The same Xilinx IP configurations, as packaged
xgui/                             The IP's customisation GUI
```

What it does: it waits for our interrogation, then delays it by 50 µs plus the round trip for the
distance set on the VIO. Then it replies with a 7 µs / 12 µs pulse pair on a 10 MHz carrier.

It can also:

- move in 1 km steps at the set speed,
- answer only a set percentage of interrogations,
- send squitter pulse pairs at up to 2500 per second.

An older `new.zip` came with the hand-out: a copy of the sources for a 50 MHz clock. It was
removed, and it is still in the git history (commit `2d293b3`) if ever needed.
