# Cartoon IP interface

## Modules

* `cartoon_accel`: standalone AXI register and frame-processing wrapper.
* `cartoon_frame_engine`: BRAM-oriented frame processing engine.
* `cartoon_soc_accel`: integration wrapper with upload/camera source control,
  status registers, and display readout.
* `frame_buffer_dp` and `frame_buffer_tdp`: synthesizable frame-buffer
  building blocks.

## Register summary

The integration wrapper exposes the following register groups. Exact timing
and bus handshake behavior is defined by the RTL and should be verified by the
downstream system's bus adapter.

| Offset | Function |
| ---: | --- |
| `0x0000` | IP identifier |
| `0x0004` | IP version |
| `0x0008` | Control/start and source control |
| `0x000C` | Status |
| `0x0010` | Processing mode |
| `0x0014` | Threshold |
| `0x0018` | Posterization/grade |
| `0x001C` | Edge color |
| `0x0020` | Cycle count |
| `0x0024` | Image size |
| `0x0028` | Capability bits |
| `0x002C` | Effect strength |
| `0x0030` | Adaptive mode |
| `0x8000` | Uploaded RGB565 frame window |

The RTL is the authoritative definition if this summary and an implementation
detail differ.
