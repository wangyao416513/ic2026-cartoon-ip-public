# IC2026 Cartoon Image Processing IP

This repository contains the team-developed RTL implementation of the
cartoon/image-processing accelerator submitted for IC2026.

## Scope

The public release is intentionally limited to the self-developed image IP
and its focused simulation testbenches. It does not contain the contest
company's platform files, board manuals, pin maps, schematics, processor core,
SoC interconnect, vendor-generated Vivado files, camera initialization tables,
or any competition submission package.

## Contents

* `rtl/cartoon/`: AXI-register image accelerator, frame engine, frame buffers,
  and the standalone wrapper.
* `sim/cartoon/`: focused Verilog testbenches for the accelerator and frame
  engine.
* `docs/`: public interface and verification notes.

## Integration boundary

`cartoon_soc_accel` is the integration-facing module. A host system supplies
the AXI-Lite-like register transactions, frame upload signals, optional camera
frame signals, and display read address. The host system is responsible for
clock/reset generation, board I/O, CPU, interconnect, memory mapping, and
vendor primitives.

The original full system used third-party or platform-provided components.
Those components are deliberately omitted here; obtain them from their
respective upstream or authorized distribution channels.

## Verification

The testbenches are plain Verilog and exercise register identification,
capability reporting, frame upload, processing start, and frame-engine
completion. Simulator-specific commands are intentionally not tied to a
particular vendor installation.

## License

Team-authored files in this repository are released under the MIT License;
see `LICENSE`. This license applies only to files authored by the team and
does not grant rights to omitted third-party or platform components.

## Attribution

See `THIRD_PARTY_NOTICES.md` for the boundary between team-authored code and
omitted dependencies. Copyright notices in any future imported dependency
must be retained and its license followed.
