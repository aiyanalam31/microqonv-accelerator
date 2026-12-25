# MicroQonv-Inspired Convolution Accelerator

A SystemVerilog project exploring signed INT8 convolution, on-demand window addressing, and memory-efficient activation layouts inspired by MicroQonv.

The current hardware computes all four outputs of a fixed 4 × 4 image using a serial 3 × 3 convolution datapath. A separately verified register buffer stores the 16 activations and nine weights. Integrating that buffer with the image controller is the next milestone; layout-aware buffering and quantitative memory-efficiency comparisons remain future work.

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

The RTL separates combinational next-value logic from register updates. The address generator uses five registers: row base, kernel column, weight address, valid, and done.

### Supported hardware scope

- Signed INT8 activations and weights; signed INT32 accumulation.
- One input channel and one filter per window operation.
- Fixed 3 × 3 kernel, stride 1, no padding or bias.
- Row-major activation storage.
- Parameterized image row width and address width; `ADDR_WIDTH >= 2`.
- Externally selected window base address; the caller must ensure the window fits and addresses do not overflow.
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

`microqonv_buffer` is currently verified separately from `image_conv`:

- At a rising clock edge, `load_valid` enables a write of signed `load_data[7:0]` to `load_addr[3:0]`.
- `load_weight = 0` selects the 16-entry activation bank; `load_weight = 1` selects the nine-entry weight bank. Weight writes to addresses 9–15 are ignored.
- `image_addr[7:0]` and `weight_addr[3:0]` independently select combinational signed INT8 outputs. Out-of-range reads return zero.
- Asserting `n_rst = 0` asynchronously clears every storage register. Unselected registers hold their contents.
- Load all operands before computation and do not write during computation. The standalone buffer has no busy input and does not enforce this operating restriction.

The banks contain 200 data bits in total. This is register storage, not an SRAM macro. End-to-end operation from loaded storage remains to be verified after top-level integration.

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

These are directed checks, not exhaustive verification or a coverage percentage. Netlist tests used a temporary **40 ns clock period**. A passing test period is not a measured maximum operating frequency or physical timing signoff.

These results were reported from the development environment; this README update does not constitute a new simulation run or formal equivalence check of the GitHub snapshot.

Course-specific FuseSoC core files, synthesis scripts, technology libraries, netlists, and waveform layouts are maintained separately and are not distributed in this repository. Gate-level tests require that external setup.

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

## Next milestones

- Draw and implement the top-level connection between `microqonv_buffer` and `image_conv`.
- Verify loading operands, starting computation, collecting four outputs, restart, reset, and the policy for writes during computation.
- Run Python-vector comparisons through the integrated buffered accelerator in RTL and netlist simulation.
- Record updated synthesis results for the resettable buffer and integrated design under explicit timing constraints.
- Add explicit memory response timing when introducing synchronous memory.
- Extend addressing and buffering to the chosen channel/batch layout.
- Measure cycles, utilization, memory reads/writes, and temporary storage on matched workloads.
- Reconcile synthesis timing constraints with simulation delays before claiming an operating frequency.

This is a MicroQonv-inspired project, not a complete reproduction of its numerical formats, training support, or reported performance results.
