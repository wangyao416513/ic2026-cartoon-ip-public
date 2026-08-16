# Verification scope

The public testbenches cover the standalone frame engine and accelerator
register/frame flow. They are intentionally independent of the competition
CPU, SoC interconnect, board constraints, camera module, display controller,
Ethernet PHY, and vendor-specific Vivado project.

For a local simulation, compile the files under `rtl/cartoon/` together with
the selected testbench under `sim/cartoon/` using the Verilog simulator of
your choice. The testbench source contains the expected identifier,
capability, frame upload, start, and completion checks.
