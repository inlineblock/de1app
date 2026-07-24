# Eureka Scale Lab

A native macOS CoreBluetooth test bench for Eureka Precisa, Krell CFS-9002,
and compatible LSJ-001 coffee scales.

The app uses the protocol already implemented by de1app:

- Service: `FFF0`
- Weight/status notifications: `FFF1`
- Commands: `FFF2`
- Tare: `AA 02 31 31`
- Reset timer: `AA 02 35 35`

## Build and run

```sh
chmod +x Scripts/build_app.sh
Scripts/build_app.sh
open "build/Eureka Scale Lab.app"
```

macOS will ask for Bluetooth permission on first launch. Turn the scale on,
choose `CFS-9002` or `LSJ-001` in the sidebar, and wait for a live weight.
The packaged app is sandboxed with Bluetooth device access and includes the
required Bluetooth privacy description.

## Experiments

- **Tare only** sends one clean tare without a preceding timer command.
- **Current app** models the v1.46.1 behavior: timer reset, next-packet tare,
  and a 1,000 ms holdoff inside a 900 ms pre-flow window.
- **2023 app** uses the same sequence but retries nonzero readings every
  200 ms during that window.
- **Settled write** waits 400 ms between timer reset and tare.

The guided runner waits for a stable nonzero load, runs and scores a trial,
then waits for a physical weight change. Alternately placing and removing a
weight allows repeated trials because each successful tare establishes a new
zero point.
