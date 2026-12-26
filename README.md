# MicroQonv-Inspired Convolution Accelerator

A SystemVerilog project exploring signed INT8 convolution, on-demand window addressing, and memory-efficient activation layouts inspired by MicroQonv.

The current hardware loads a fixed 4 × 4 image and 3 × 3 kernel into register storage, then computes all four signed INT32 convolution outputs using a serial INT8 MAC datapath. The integrated buffered accelerator passes directed and Python-reference tests in both RTL and synthesized-netlist simulation. Layout-aware buffering and comparative memory-efficiency studies remain future work.

## Research inspiration

This project is inspired by [MicroQonv: Reshaping Convolution Tensors for Efficient Microscaling in Training and Inference](https://arxiv.org/abs/2609.28358), Romain Facq, Sami Ben Ali, and Olivier Sentieys (2026).

The paper explores tensor organization and microscaling for convolution. This repository currently provides an independent signed INT8 convolution prototype with on-demand window addressing and operand storage. It does not yet implement the paper’s microscaling formats, channel-batch-first im2col, or training operations, and does not claim to reproduce its reported efficiency results.

## Current implementation

| Module | Function |
| --- | --- |
| [quant_mac](rtl/quant_mac.sv) | Signed 8-bit multiplication with a 32-bit accumulating result; asynchronous active-low reset, synchronous clear, and accumulation enable. |
| [conv_engine](rtl/conv_engine.sv) | Sequences a dot product with configurable `NUM_TERMS` (default 9), pauses when input is invalid, and pulses completion. |
| [window_addr_gen](rtl/window_addr_gen.sv) | Generates activation and weight addresses for one fixed 3 × 3 window; holds addresses during stalls. |
| [window_conv](rtl/window_conv.sv) | Coordinates the address generator and engine so each accepted pair advances both blocks together. |
| [image_conv](rtl/image_conv.sv) | Traverses four windows of a fixed 4 × 4 image and emits indexed signed INT32 results using an IDLE/LAUNCH/WAIT_RESULT/EMIT/FINISH FSM. |
| [microqonv_buffer](rtl/microqonv_buffer.sv) | Stores 16 signed INT8 activations and nine signed INT8 weights, with individually enabled synchronous writes, combinational reads, and asynchronous active-low reset. |

| [microqonv_top](rtl/microqonv_top.sv) | Integrates the operand buffer and image controller, blocks loading writes while busy, and exposes indexed results and completion. |

The RTL separates combinational next-value logic from register updates. The address generator uses five registers: row base, kernel column, weight address, valid, and done.

### Supported hardware scope

- Signed INT8 activations and weights; signed INT32 accumulation.
- One input channel and one filter per window operation.
- Fixed 3 × 3 kernel, stride 1, no padding or bias.
- Row-major activation storage.
- The standalone window modules parameterize image row width and address width; `ADDR_WIDTH >= 2`.
- The standalone `window_conv` accepts an externally selected base address; its caller must ensure the window fits and addresses do not overflow.
- `window_conv` and `image_conv` use combinational external operand reads, with `data_valid` indicating that both operands correspond to the current addresses.
- `image_conv` has a fixed 4 × 4 input and 2 × 2 output; its window bases are 0, 1, 4, and 5.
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

`image_conv` starts these windows automatically in row-major output order. `output_valid` marks each result, and the two-bit `window_index` identifies its position (0–3). `done` pulses after the fourth result. There is no output backpressure interface; the consumer must capture each valid result. A new start is accepted only in IDLE, not in FINISH.

A synchronous RAM interface will require explicit handling of response latency.

## Operand buffer

`microqonv_buffer` is verified both independently and as part of `microqonv_top`:

- At a rising clock edge, `load_valid` enables a write of signed `load_data[7:0]` to `load_addr[3:0]`.
- `load_weight = 0` selects the 16-entry activation bank; `load_weight = 1` selects the nine-entry weight bank. Weight writes to addresses 9–15 are ignored.
- `image_addr[7:0]` and `weight_addr[3:0]` independently select combinational signed INT8 outputs. Out-of-range reads return zero.
- Asserting `n_rst = 0` asynchronously clears every storage register. Unselected registers hold their contents.
- Load all operands before computation and do not write during computation. The standalone buffer has no busy input and does not enforce this operating restriction.

The banks contain 200 data bits in total. This is register storage, not an SRAM macro.

### Integrated top-level interface

1. Assert active-low `n_rst` to reset the controller and operand banks.
2. Load all 16 activations and nine weights through the loading interface while idle.
3. Deassert `load_valid`, then pulse `start` for one clock cycle.
4. Capture signed `output_data[31:0]` and `window_index[1:0]` whenever `output_valid` is high. Indices 0–3 identify the row-major 2 × 2 result.
5. Observe the one-cycle `done` pulse after the fourth output. Wait until the controller returns to IDLE before starting another image.

The wrapper uses `buffer_load_valid = load_valid && !busy`, so writes while busy are ignored. Its internal `read_valid` drives `data_valid` because the buffer provides combinational reads. No operand-completeness tracking or output backpressure is implemented; the caller must load all operands and capture each valid output. Stored operands can be reused for another run without reloading until reset or overwritten.

## Verification status

The development environment has reported passing RTL and synthesized-netlist simulations:

| Testbench | Reported checks | Main coverage |
| --- | ---: | --- |
| `tb_quant_mac` | 14 | Signed products, accumulation, hold, clear priority, reset, and INT8 boundary operands |
| `tb_conv_engine` | 29 | Term counting, stalls, completion timing, restart, and reset while busy |
| `tb_window_addr_gen` | 52 | Window address sequences, captured base address, stalls, and completion |
| `tb_window_conv` | 220 | Four window positions, intermediate sums, signed weights, stalls, and reset/restart |
| `tb_image_conv` | Passing directed tests | Automatic four-window traversal, output sequencing, stalls, and reset/restart |
| `tb_image_conv_vectors` | 106 cases / 424 outputs | Six directed and 100 seeded random INT8 cases compared against the Python integer reference |
| `tb_microqonv_buffer` | 797 | Both banks, signed values, write decoding, disabled and invalid writes, synchronous-write behavior, simultaneous reads, invalid reads, and idle retention |
| `tb_microqonv_top` | 1,568 | Complete loading-to-result flow, signed and boundary operands, restart without reloading, blocked writes while busy, and reset recovery |
| `tb_microqonv_top_vectors` | 106 cases / 424 outputs | Integrated buffered accelerator compared with Python, including loading and computation latency measurements |

The top-level vector suite contains six directed cases and 100 seeded random cases. All 106 cases and 424 outputs pass in both RTL and synthesized-netlist simulation. The constrained netlist also passes all 1,568 directed top-level checks. Check counts are not a coverage percentage or exhaustive verification.

Top-level tests use a **40 ns clock period (25 MHz)**, matching the current synthesis clock constraint. This is a verified simulation operating point, not a measured maximum operating frequency or physical timing signoff.

These results were reported from the development environment; this README update does not constitute a new simulation run or formal equivalence check of the GitHub snapshot.

Course-specific FuseSoC core files, synthesis scripts, technology libraries, netlists, and waveform layouts are maintained separately and are not distributed in this repository. Gate-level tests require that external setup.

## Measured performance

RTL and synthesized-netlist vector simulations report identical metrics across all 106 cases:

| Measurement | Per image | At 25 MHz |
| --- | ---: | ---: |
| Output values | 4 | — |
| Useful MAC operations | 36 | — |
| Operand-loading writes | 25 (16 activations + 9 weights) | — |
| Compute latency: accepted start → completion | 48 cycles | 1.92 µs |
| Compute control overhead | 12 cycles | 0.48 µs |
| Compute MAC utilization | 75.00% (36 / 48) | — |
| Loading span: first accepted write → last accepted write | 48 cycles | 1.92 µs |
| Handoff: last accepted write → accepted start | 2 cycles | 0.08 µs |
| First accepted write → completion | 98 cycles | 3.92 µs |

Compute latency is constant: minimum, maximum, and average are all 48 cycles. Across the suite, 2,650 operand writes produce 424 matching outputs.

Intervals are measured between rising-edge timestamps, excluding the testbench’s post-edge checking delays. The loading span includes deliberate gaps in the current write task: it is not a maximum loading-rate result. For reference, 25 consecutive accepted writes span 24 clock periods from the first acceptance edge to the last. The 98-cycle measurement excludes reset, preparation before the first accepted write, and inter-case checking, so it is not a sustained image initiation interval.

These measurements do not establish a memory-traffic reduction against a matched baseline or an energy-efficiency improvement.

## Constrained synthesis results

The integrated `microqonv_top` was synthesized with Design Compiler using the AMI 0.5 µm / `osu05_stdcells` library and the following provisional interface assumptions:

- Clock period: 40 ns (25 MHz).
- Input delay: 5 ns for start and operand-loading inputs.
- Output delay: 5 ns for result and status outputs.
- Asynchronous reset excluded from the input-delay assignment.

| Reported result | Value |
| --- | ---: |
| Worst reported setup-path arrival time | 20.72 ns |
| Required arrival time | 39.78 ns |
| Worst reported setup slack | **+19.07 ns — MET** |
| Synthesized cell area | **819,675 µm² (0.820 mm²)** |
| Estimated dynamic power | 17.4128 mW |
| Estimated static power | 259.0566 nW |

The timing report uses typical library conditions and an ideal clock. The worst reported path runs from the address generator’s row-base register, through buffer read selection, multiplication, and the accumulator adder, into the MAC result register. Small arithmetic differences in printed timing values are due to report rounding.

These are synthesis estimates, not post-layout timing signoff or total chip area. Interface delays are assumed budgets; output loading and a physical clock tree are not fully characterized. Maximum frequency has not been established. The power report warns of unannotated primary inputs and sequential outputs: no workload-derived switching activity was supplied, so the power values are not measured hardware power or a validated energy-per-image result.

The regenerated constrained netlist passed the directed and Python-vector regressions with the same 48-cycle computation latency and 98-cycle testbench first-write-to-completion interval.

## Software models

The [model](model/) directory contains NumPy implementations for exploring data organization:

| File | Status |
| --- | --- |
| [reference_conv.py](model/reference_conv.py) | Direct NCHW floating-point convolution reference, stride 1 and no padding |
| [im2col.py](model/im2col.py) | Explicit im2col transformation and matrix-multiplication convolution, with an example comparison against the reference |
| [microqonv_layout.py](model/microqonv_layout.py) | NCHW-to-HWCN layout conversion and direct convolution from that layout without a materialized im2col matrix |
| [reference_conv_int.py](model/reference_conv_int.py) | Integer reference for fixed 4 × 4 signed INT8 inputs and 3 × 3 kernels, with five passing directed reference tests |
| [generate_vectors.py](model/generate_vectors.py) | Generates six directed plus 100 seeded random cases by default, with two’s-complement hex files and a manifest in `vectors/` |
| `quantization.py` | Placeholder |
| `analysis/memory_analysis.py`, `results/metrics.csv` | Placeholders |

The integer reference supplies the expected signed INT32 outputs used by the RTL vector testbench. The earlier layout exploration models use floating-point arithmetic. The layout model alone does not establish reduced external traffic or a throughput improvement.

With Python and NumPy installed, the example scripts can be invoked from the repository root:

```bash
python model/reference_conv.py
python model/im2col.py
python model/microqonv_layout.py
python model/reference_conv_int.py
python model/generate_vectors.py --random-cases 100 --seed 337
```

## RTL diagrams

The diagrams document the datapath and control structure.

### MAC

![MAC RTL diagram](rtl/diagram/microqonv-accelerator.drawio.png)

### Convolution engine

![Convolution engine RTL diagram](rtl/diagram/microqonv-accelerator-conv_engine.drawio.png)

### Window address generator

![Window address generator RTL diagram](rtl/diagram/microqonv-accelerator-window_addr_gen.drawio.png)

### Image controller

![Image controller FSM](rtl/diagram/microqonv-accelerator-image_conv_fsm.drawio.png)

![Image controller RTL diagram](rtl/diagram/microqonv-accelerator-image_conv_rtl.drawio.png)

### Operand buffer

![Operand buffer RTL diagram](rtl/diagram/microqonv-accelerator-microqonv_buffer.drawio.png)

### Integrated accelerator

![Integrated accelerator RTL diagram](rtl/diagram/microqonv-accelerator-microqonv_top.drawio.png)

## Next milestones

- Test consecutive-cycle loading and measure sustained image initiation interval separately from single-image latency.
- Compare external operand traffic and temporary storage against a clearly defined im2col baseline on matched workloads.
- Annotate representative switching activity before drawing power or energy comparisons.
- Extend addressing and buffering to the chosen channel/batch layout and, later, the paper’s microscaling approach.
- Add explicit memory response timing when introducing synchronous memory.
- Refine interface constraints and perform further timing analysis before claiming maximum frequency.

This is a MicroQonv-inspired project, not a complete reproduction of its numerical formats, training support, or reported performance results.
