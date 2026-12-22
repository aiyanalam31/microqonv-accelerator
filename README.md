# MicroQonv-Inspired Convolution Accelerator

A SystemVerilog project exploring signed INT8 convolution, on-demand window addressing, and memory-efficient activation layouts inspired by MicroQonv.

The current hardware implements a serial, single-window convolution datapath. The longer-term goal is to compare materialized im2col with a channel/batch-contiguous layout and buffered window generation. Full-image hardware traversal, layout-aware buffering, and quantitative memory-efficiency results are still in development.

## Current implementation

| Module | Function |
| --- | --- |
| [quant_mac](rtl/quant_mac.sv) | Signed 8-bit multiplication with a 32-bit accumulating result; asynchronous active-low reset, synchronous clear, and accumulation enable. |
| [conv_engine](rtl/conv_engine.sv) | Sequences a dot product with configurable `NUM_TERMS` (default 9), pauses when input is invalid, and pulses completion. |
| [window_addr_gen](rtl/window_addr_gen.sv) | Generates activation and weight addresses for one fixed 3 × 3 window; holds addresses during stalls. |
| [window_conv](rtl/window_conv.sv) | Coordinates the address generator and engine so each accepted pair advances both blocks together. |

The RTL separates combinational next-value logic from register updates. The address generator uses five registers: row base, kernel column, weight address, valid, and done.

### Supported hardware scope

- Signed INT8 activations and weights; signed INT32 accumulation.
- One input channel and one filter per window operation.
- Fixed 3 × 3 kernel, stride 1, no padding or bias.
- Row-major activation storage.
- Parameterized image row width and address width; `ADDR_WIDTH >= 2`.
- Externally selected window base address; the caller must ensure the window fits and addresses do not overflow.
- Combinational external memory reads, with `data_valid` indicating that both operands correspond to the current addresses.
- No saturation or requantization stage.

## Window interface

Pulse `start` while idle to capture `base_addr` and clear the running sum. The start edge initializes the computation; it does not consume an operand pair.

When `read_valid && data_valid` is high at a rising edge, the MAC accumulates one activation–weight product and the address generator advances. When data is unavailable, both preserve their progress.

After the ninth accepted pair, `done` pulses, `busy` deasserts, and `result` contains the completed sum. The result remains available until another start or reset. Starts during processing are ignored.

For a 4 × 4 image containing values 1–16 and an all-ones kernel:

| Window base address | Activation addresses | Result |
| --- | --- | ---: |
| 0 | 0, 1, 2, 4, 5, 6, 8, 9, 10 | 54 |
| 1 | 1, 2, 3, 5, 6, 7, 9, 10, 11 | 63 |
| 4 | 4, 5, 6, 8, 9, 10, 12, 13, 14 | 90 |
| 5 | 5, 6, 7, 9, 10, 11, 13, 14, 15 | 99 |

These windows are currently started separately by the testbench. A synchronous RAM interface will require explicit handling of response latency.

## Verification status

The development environment has reported passing RTL and synthesized-netlist simulations:

| Testbench | Reported checks | Main coverage |
| --- | ---: | --- |
| `tb_quant_mac` | 14 | Signed products, accumulation, hold, clear priority, reset, and INT8 boundary operands |
| `tb_conv_engine` | 29 | Term counting, stalls, completion timing, restart, and reset while busy |
| `tb_window_addr_gen` | 52 | Window address sequences, captured base address, stalls, and completion |
| `tb_window_conv` | 220 | Four window positions, intermediate sums, signed weights, stalls, and reset/restart |

These are directed checks, not exhaustive verification or a coverage percentage. Netlist tests used a temporary **40 ns clock period**. A passing test period is not a measured maximum operating frequency or physical timing signoff.

### Repository synchronization note

The local verification results above do not yet establish that this committed snapshot passes. At this README update, two committed lines differ from the corrected RTL used during development:

- `rtl/quant_mac.sv` contains `accumulator = accumulator + product_extended;` in combinational logic. The intended expression is `accumulator = result + product_extended;`, using the registered result as feedback.
- `rtl/window_conv.sv` contains `start & !busy & ~!addr_valid`. The intended start condition is `start && !busy && !addr_valid`.

The committed testbenches also retain 10 ns clocks rather than the temporary 40 ns netlist-test setting. Synchronize the tested local versions and rerun verification before treating this checkout as the verified release.

Course-specific FuseSoC core files, synthesis scripts, technology libraries, netlists, and waveform layouts are maintained separately and are not distributed in this repository. Gate-level tests require that external setup.

## Software models

The [model](model/) directory contains NumPy implementations for exploring data organization:

| File | Status |
| --- | --- |
| [reference_conv.py](model/reference_conv.py) | Direct NCHW floating-point convolution reference, stride 1 and no padding |
| [im2col.py](model/im2col.py) | Explicit im2col transformation and matrix-multiplication convolution, with an example comparison against the reference |
| [microqonv_layout.py](model/microqonv_layout.py) | NCHW-to-HWCN layout conversion and direct convolution from that layout without a materialized im2col matrix |
| `generate_vectors.py`, `quantization.py` | Placeholders |
| `analysis/memory_analysis.py`, `results/metrics.csv` | Placeholders |

The software models currently use floating-point arithmetic and are not yet a bit-accurate golden model for the INT8 RTL. The layout model does not establish hardware buffering, reduced external traffic, or a throughput improvement.

With Python and NumPy installed, the example scripts can be invoked from the repository root:

```bash
python model/reference_conv.py
python model/im2col.py
python model/microqonv_layout.py
```

## RTL diagrams

The diagrams document the datapath and control structure.

### MAC

![MAC RTL diagram](rtl/diagram/microqonv-accelerator.drawio.png)

### Convolution engine

![Convolution engine RTL diagram](rtl/diagram/microqonv-accelerator-conv_engine.drawio.png)

### Window address generator

![Window address generator RTL diagram](rtl/diagram/microqonv-accelerator-window_addr_gen.drawio.png)

## Next milestones

- Synchronize the corrected, locally tested RTL and simulation settings with this repository.
- Design the `image_conv` FSM and RTL diagram, then implement automatic traversal of all valid output windows.
- Build a bit-accurate integer reference and automated RTL test-vector comparison.
- Add explicit memory response timing and on-chip activation reuse.
- Extend addressing and buffering to the chosen channel/batch layout.
- Measure cycles, utilization, memory reads/writes, and temporary storage on matched workloads.
- Reconcile synthesis timing constraints with simulation delays before claiming an operating frequency.

This is a MicroQonv-inspired project, not a complete reproduction of its numerical formats, training support, or reported performance results.
