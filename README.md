# HSF3 Pipelined Floating Point Fused Multiply-Adder (FPFMA-PIPE)

[![License: SHL-2.1](https://img.shields.io/badge/License-SHL--2.1-blue.svg)](LICENSE.SHL-2.1)
[![Language: SystemVerilog](https://img.shields.io/badge/Language-SystemVerilog-informational.svg)](proj)
[![Package Manager: FuseSoC](https://img.shields.io/badge/Package%20Manager-FuseSoC-success.svg)](https://github.com/olofk/fusesoc)
[![CI Lint & Sim](https://github.com/hasu-ic-club/hsf3-fpfma-pipe/actions/workflows/ci-lint-sim-verilator.yml/badge.svg)](https://github.com/hasu-ic-club/hsf3-fpfma-pipe/actions/workflows/ci-lint-sim-verilator.yml)

HSF3 is a pipelined, parameterized floating-point fused multiply-adder (FMA).
The exponent and mantissa widths of the multiplier and accumulator can be configured independently to support both same-precision and mixed-precision formats.

## Recent Updates
See the [CHANGES](CHANGES.md) file for the full update log.

## Features
- Fully pipelined architecture with II = 1
- Configurable 5 to 10-stage pipeline latency (`LATENCY`) with optional 5-bit manual slice override (`MANUAL_SLICE`)
- Independent multiplier and accumulator floating-point formats, supporting same-precision and mixed-precision FMA
- Parameterized IEEE 754 rounding modes (`FP_ROUND_MODE`):
  - Round to Nearest, Ties to Even (`0`)
  - Round Toward Zero (`1`)
  - Round Toward Positive Infinity (`2`)
  - Round Toward Negative Infinity (`3`)
- Optional last-stage control pipeline registers (`EN_LAST_CTRL_PIPE`) to break `READY` timing paths
- Optional DAZ/FTZ mode (`EN_DAZ_FTZ_MODE`) for lower area and higher fMax when subnormals are not needed
- Full IEEE 754 exception handling for NaN, Infinity, signed zeros, and subnormal operands/results
- Multi-simulator Cocotb verification (Verilator, Cadence Xcelium, Synopsys VCS) and multi-tool static lint (Slang, Verilator, Verible)

## Performance

Summary of baseline (`LATENCY = 5`) and peak-`fMax` configurations (`FP_ROUND_MODE = 0` RNE, `EN_LAST_CTRL_PIPE = 0`, `MANUAL_SLICE = 0`). See [EVALUATION_RESULT.md](EVALUATION_RESULT.md) for the full sweep across `FP32`, `BF16`, `FP8 E4M3`, `BF16×BF16+FP32`, and `FP8 E4M3×FP8 E4M3+BF16` (`LATENCY = 5..10`, `EN_DAZ_FTZ_MODE = 0/1`).

### FPGA
Post-synthesis estimates from Synplify (`W-2024.09`) targeting Xilinx Kintex UltraScale+ `XCKU5P-FFVA676-1-E` (`disable_io_insertion = true`, [`eval_timing_constraint.sdc`](proj/constraints/fpga_eval/eval_timing_constraint.sdc)):

| Configuration | `EN_DAZ_FTZ_MODE` | Latency | Constraint | II | LUTs | FFs | DSP48 | Est. fMax |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| FP32 RNE (IEEE 754) | `0` | 5 cycles | 350 MHz | 1 | 1380 (1197) | 433 | 2 | 277.1 MHz |
| FP32 RNE (IEEE 754) | `0` | 9 cycles | 500 MHz | 1 | 1422 (1303) | 782 | 2 | 497.5 MHz |
| FP32 RNE (DAZ/FTZ) | `1` | 5 cycles | 400 MHz | 1 | 1037 (981) | 379 | 2 | 434.0 MHz |
| FP32 RNE (DAZ/FTZ) | `1` | 9 cycles | 520 MHz | 1 | 1067 (978) | 662 | 2 | 538.8 MHz |
| BF16 RNE (DAZ/FTZ) | `1` | 5 cycles | 450 MHz | 1 | 454 (396) | 217 | 1 | 399.2 MHz |
| BF16 RNE (DAZ/FTZ) | `1` | 9 cycles | 500 MHz | 1 | 394 (340) | 353 | 1 | 470.6 MHz |
| FP8 E4M3 RNE (DAZ/FTZ) | `1` | 5 cycles | 500 MHz | 1 | 239 (212) | 120 | 1 | 465.7 MHz |
| FP8 E4M3 RNE (DAZ/FTZ) | `1` | 7 cycles | 550 MHz | 1 | 220 (205) | 160 | 1 | 510.0 MHz |
| BF16×BF16+FP32 RNE (DAZ/FTZ) | `1` | 5 cycles | 420 MHz | 1 | 847 (768) | 290 | 1 | 362.3 MHz |
| BF16×BF16+FP32 RNE (DAZ/FTZ) | `1` | 10 cycles | 520 MHz | 1 | 781 (698) | 592 | 1 | 430.1 MHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (DAZ/FTZ) | `1` | 5 cycles | 450 MHz | 1 | 374 (333) | 196 | 1 | 398.5 MHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (DAZ/FTZ) | `1` | 10 cycles | 520 MHz | 1 | 358 (324) | 324 | 1 | 483.3 MHz |

- Values in `LUTs` are shown as `unpacked (packed Total LUTs)` as reported by Synplify. At peak `fMax`, `FP32` (`2 DSP48E2`) is bounded by the `DSP48E2` cascade path (`P -> C`), while the `1 DSP48E2` formats (`BF16`, `FP8 E4M3`, `BF16×BF16+FP32`, `FP8 E4M3×FP8 E4M3+BF16`) are bounded by the `DSP48E2.P -> AALU` path.

### ASIC
Post-synthesis estimates from Synopsys Design Compiler (`O-2018.06-SP1`, `compile_ultra` at `LATENCY = 5`; `compile_ultra -retime` with `DC_RETIME_MODE = cmul` and `DC_GATE_CLOCK = 0` at `LATENCY = 6..10`) targeting the TSMC 16FFC standard cell library (`tcbn16ffcllbwp16p90`, `TT`, `0.8 V`, `85 °C`, CCS, `ZeroWireload`, `50 ps` setup uncertainty, `15%` I/O delay, [`eval_timing_constraint_16nm.sdc`](proj/constraints/asic_eval/tcbn16/eval_timing_constraint_16nm.sdc)):

| Configuration | `EN_DAZ_FTZ_MODE` | Latency | Constraint | II | Cell Area (μm²) | Gate Equiv. (kGE) | FFs | Est. Power (mW) | Est. fMax |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| FP32 RNE (IEEE 754) | `0` | 5 cycles | 2.00 GHz | 1 | 2953.0 | 14.24 | 420 | 6.64 | 1.75 GHz |
| FP32 RNE (IEEE 754) | `0` | 10 cycles | 2.50 GHz | 1 | 3796.7 | 18.31 | 1188 | 13.44 | 2.13 GHz |
| FP32 RNE (DAZ/FTZ) | `1` | 5 cycles | 2.00 GHz | 1 | 2649.4 | 12.78 | 419 | 6.25 | 1.76 GHz |
| FP32 RNE (DAZ/FTZ) | `1` | 10 cycles | 2.63 GHz | 1 | 3620.4 | 17.46 | 1209 | 14.44 | 2.09 GHz |
| BF16 RNE (DAZ/FTZ) | `1` | 5 cycles | 2.78 GHz | 1 | 878.7 | 4.24 | 211 | 2.86 | 2.52 GHz |
| BF16 RNE (DAZ/FTZ) | `1` | 7 cycles | 3.03 GHz | 1 | 1029.9 | 4.97 | 333 | 4.19 | 2.65 GHz |
| FP8 E4M3 RNE (DAZ/FTZ) | `1` | 5 cycles | 3.57 GHz | 1 | 439.9 | 2.12 | 129 | 2.12 | 3.17 GHz |
| FP8 E4M3 RNE (DAZ/FTZ) | `1` | 8 cycles | 4.00 GHz | 1 | 565.6 | 2.73 | 220 | 3.49 | 3.40 GHz |
| BF16×BF16+FP32 RNE (DAZ/FTZ) | `1` | 5 cycles | 2.63 GHz | 1 | 1365.8 | 6.59 | 313 | 4.05 | 2.53 GHz |
| BF16×BF16+FP32 RNE (DAZ/FTZ) | `1` | 10 cycles | 3.12 GHz | 1 | 1775.1 | 8.56 | 664 | 7.83 | 2.68 GHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (DAZ/FTZ) | `1` | 5 cycles | 3.12 GHz | 1 | 658.3 | 3.17 | 176 | 2.46 | 3.03 GHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (DAZ/FTZ) | `1` | 10 cycles | 3.70 GHz | 1 | 854.2 | 4.12 | 364 | 4.73 | 3.38 GHz |

- Gate equivalents (`kGE`) are normalized to `ND2D1BWP16P90` (`0.20736 μm²`). `Est. Power` is evaluated at each row's constrained clock frequency with default switching activity, and `Est. fMax` includes `50 ps` setup clock uncertainty.

## Getting Started

### Environment Requirements
This IP is organized with [FuseSoC](https://github.com/olofk/fusesoc) and verified using `hasunosora-hdl-test-tools`.

Install the Python environment with `uv` (recommended) or `pip`:

```bash
# Recommended: uv
uv sync

# Or standard pip inside a virtual environment
pip install -e .
```

External EDA tools expected on `PATH`:
- Simulation: `verilator` (default, `>= 5.x`), `xrun` (Cadence Xcelium), `vcs` (Synopsys VCS)
- Static lint: `slang`, `verilator`, `verible-verilog-lint` (missing linters are automatically skipped)
- Synthesis (optional): `synplify_premier_dp` (FPGA), `dc_shell-t` (ASIC, Synopsys Design Compiler)

### RTL Infrastructure Dependencies
This IP core depends on the [Hasunosora HDL Infrastructure Library](https://github.com/hasu-ic-club/hasunosora-hdl-infra).
The library is pre-configured in [`fusesoc.conf`](fusesoc.conf). Fetch or update it before running lint or simulation:

```bash
uv run fusesoc --config=fusesoc.conf library update
```

### Running Lint and Simulation with Pytest

Run commands from the repository root:

```bash
# Run everything (static lint + all Cocotb simulations on Verilator)
uv run pytest

# Run static lint only (Slang, Verilator, Verible)
uv run pytest -m lint
uv run pytest -m lint --lint-tools=slang,verilator

# Run Cocotb simulations only (default simulator: Verilator)
uv run pytest -m sim

# Filter by format, rounding mode, or special case name
uv run pytest -m sim -k "fp32_rne"
uv run pytest -m sim -k "fp8"
uv run pytest -m sim -k "rtn"
uv run pytest -m sim -k "last_ctrl_pipe"
uv run pytest -m sim -k "daz_ftz"
uv run pytest -m sim -k "lat10"
uv run pytest -m sim -k "slice"
uv run pytest -m sim -k "mix_"

# Switch simulator backend to Cadence Xcelium or Synopsys VCS
uv run pytest -m sim --tool=xcelium -k "fp32_rne"
uv run pytest -m sim --tool=vcs -k "fp32_rne"

# Choose a stimulus profile (defined in test/sim_config.yaml: quick, default, long)
uv run pytest -m sim --profile=quick
uv run pytest -m sim --profile=long -k "fp32_rne"

# Override RNG seed, random vector count, or extra simulation options
uv run pytest -m sim -k "fp32_rne" --seed=12345 --cycles=500
uv run pytest -m sim -k "e1m3_rne" --sim-opt exhaustive_bits=5 --sim-opt max_stall_cycles=2048

# Run a single Cocotb test function inside a case
COCOTB_TEST_FILTER=directed_extremes uv run pytest -m sim -k "fp32_rne"

# Dump waveforms (auto-selects format per simulator, saved under build/pytest/)
#   verilator -> dump.vcd | xcelium -> ida.db (fallback: waves.shm) | vcs -> waves.fsdb (fallback: waves.vpd)
uv run pytest -m sim -k "fp32_rne" --waves
uv run pytest -m sim -k "fp32_rne" --wave-format=fst
uv run pytest -m sim -k "fp32_rne" --tool=xcelium --waves
uv run pytest -m sim -k "fp32_rne" --tool=vcs --wave-format=vpd
```

#### Pytest CLI Options

| Option | Default | Description |
| --- | --- | --- |
| `--tool` | `verilator` | Simulator backend (`verilator`, `xcelium`, `vcs`, ...) |
| `--profile` | `default` | Stimulus profile in [`test/sim_config.yaml`](test/sim_config.yaml) (`quick`, `default`, `long`) |
| `--seed` | *(from config)* | Global RNG seed (integer or `random`) |
| `--cycles` | *(from config)* | Override `random_cycles` (number of random vectors per test) |
| `--sim-opt KEY=VALUE` | *(none)* | Repeatable override for `sim_config.yaml` options (e.g. `exhaustive_bits=6`, `max_stall_cycles=2048`, `min_drain_cycles=128`) |
| `--waves` | `false` | Enable waveform capture (`vcd` / `ida` / `shm` / `fsdb` / `vpd`) |
| `--wave-format` | `auto` | Explicit waveform format (`vcd`, `fst`, `ida`, `shm`, `fsdb`, `vpd`); implies `--waves` |
| `--lint-tools` | `slang,verilator,verible` | Comma-separated linters enabled for `test/test_ip.py` |
| `--sim-config` | `test/sim_config.yaml` | Path to global simulation config YAML |
| `--cases` | `proj/tb/cases.yaml` | Comma-separated path(s) to custom `cases.yaml` manifest(s) |

### Standalone Execution via FuseSoC

You can also invoke the `lint`, `sim`, `synth`, or `synth_dc` targets directly through FuseSoC for arbitrary parameter combinations:

```bash
# Static Verilator lint
uv run fusesoc --config=fusesoc.conf run --target=lint hasunosora:arith:fpfma_pipe

# Standalone Cocotb simulation with Verilator
PYTHONPATH=proj/tb:test \
  uv run fusesoc --config=fusesoc.conf run --target=sim hasunosora:arith:fpfma_pipe \
  --tool=verilator --MUL_EXPONENT_WIDTH=8 --MUL_MANTISSA_WIDTH=23 --ACC_EXPONENT_WIDTH=8 --ACC_MANTISSA_WIDTH=23 \
  --FP_ROUND_MODE=0 --EN_LAST_CTRL_PIPE=0 --EN_DAZ_FTZ_MODE=0 --LATENCY=5 --MANUAL_SLICE=0

# ASIC synthesis with Synopsys Design Compiler (provide your own .db standard cell library)
uv run fusesoc --config=fusesoc.conf run --target=synth_dc \
  --build-root=build/dc_fp32_rne hasunosora:arith:fpfma_pipe \
  --MUL_EXPONENT_WIDTH=8 --MUL_MANTISSA_WIDTH=23 --ACC_EXPONENT_WIDTH=8 --ACC_MANTISSA_WIDTH=23 \
  --FP_ROUND_MODE=0 --EN_LAST_CTRL_PIPE=0 --EN_DAZ_FTZ_MODE=0 --LATENCY=5 --MANUAL_SLICE=0 \
  --target_library=/path/to/stdcell.db
```

For `synth_dc`, [`proj/scripts/dc/synth.tcl`](proj/scripts/dc/synth.tcl) also recognizes optional environment variables: `DC_TARGET_LIB` (fallback if `--target_library` is omitted), `DC_LINK_LIBS`, `DC_CLK_PERIOD` (clock period in ns), `DC_SDC_FILE` (custom SDC path), `DC_MAX_CORES` (default `8`), `DC_RETIME_MODE` (`cmul` [default when MALU slice is enabled] / `full` / `off`), and `DC_GATE_CLOCK` (`0` [default] / `1`). Reports, gate-level netlist, and `.ddc` are generated under `<build-root>/hasunosora_arith_fpfma_pipe_*/synth_dc-design_compiler/reports/`.

#### Core Parameters (`sim` / `synth` / `synth_dc` Targets)

| Parameter | Default | Description |
| --- | --- | --- |
| `MUL_EXPONENT_WIDTH` | `8` | Multiplier (`op_a_in`, `op_b_in`) exponent bit width (1–32) |
| `MUL_MANTISSA_WIDTH` | `23` | Multiplier (`op_a_in`, `op_b_in`) mantissa bit width (1–128) |
| `ACC_EXPONENT_WIDTH` | `8` | Accumulator (`op_c_in`, `result_out`) exponent bit width (1–32) |
| `ACC_MANTISSA_WIDTH` | `23` | Accumulator (`op_c_in`, `result_out`) mantissa bit width (1–128) |
| `FP_ROUND_MODE` | `0` | `0`: RNE (ties to even), `1`: RTZ, `2`: RTP (+inf), `3`: RTN (-inf) |
| `EN_LAST_CTRL_PIPE` | `0` | `0`: disabled, `1`: enable control-signal registers in the final pipeline stage |
| `EN_DAZ_FTZ_MODE` | `0` | `0`: full IEEE 754 subnormal support, `1`: enable DAZ/FTZ mode |
| `LATENCY` | `5` | Pipeline latency (5–10). Automatic slicing enables intra-stage slices in order: `MALU` (6), `+Renorm` (7), `+AALU` (8), `+Preproc` (9), `+RndPack` (10) |
| `MANUAL_SLICE` | `0` | Optional 5-bit manual slice mask `[4:0]` = `{RndPack, Renorm, AALU, MALU, Preproc}` (`0` = automatic; when non-zero, the number of set bits must equal `LATENCY - 5`) |

## Testing

[`proj/tb/cases.yaml`](proj/tb/cases.yaml) defines multiple simulation configurations:
- Same-precision formats across all 4 rounding modes: FP64, FP32, FP16, BF16, FP8 E4M3/E5M2, FP4 E2M1, and minimal `E=1` / `M=1` edge widths
- Last-stage control pipeline (`EN_LAST_CTRL_PIPE=1`) and DAZ/FTZ mode (`EN_DAZ_FTZ_MODE=1`)
- Variable latency (`LATENCY = 6..10`) and manual slice overrides (`MANUAL_SLICE`)
- Mixed-precision FMA (`mix_*`, 41 cases): widening (`FP16+FP32`, `BF16+FP32`, `FP8+FP32/FP16/BF16`, `FP4+BF16`, `FP32+FP64`), narrowing and asymmetric (`FP16+BF16`, `BF16+FP16`, `FP32+FP16/BF16`), and exhaustive small-width combinations

Each configuration runs the 5 Cocotb tests in [`proj/tb/cocotb_hsf3_fpfma_pipe.py`](proj/tb/cocotb_hsf3_fpfma_pipe.py) against the arbitrary-precision Python reference model [`proj/tb/floating_point.py`](proj/tb/floating_point.py):

| Test Function | Description |
| --- | --- |
| `directed_extremes` | Checks signed zeros, NaNs, infinities, subnormal boundaries, exact cancellation, overflow rescue, rounding midpoints, and alignment shift-jam boundaries. |
| `random_binary` | Generates uniform random operand bit patterns across the full encoding space, including special values. |
| `random_finite` | Generates finite operands biased toward boundary exponents, near-cancellation, and alignment boundaries, with random input bubbles and output backpressure. |
| `exhaustive_small_width` | Checks all operand bit triples when total operand width is within `3 * exhaustive_bits` (default `15` bits), covering small same-precision and mixed-precision formats. |
| `flow_control` | Verifies pipeline latency, II = 1 streaming, stall stability and buffering under output backpressure, and mid-flight reset flushing. |

Stimulus profiles (`quick`: 200 random vectors, `default`: 2000, `long`: 100000), `seed`, `reset_cycles`, `clk_period_ns`, `exhaustive_bits`, `max_stall_cycles`, and `min_drain_cycles` are configured in [`test/sim_config.yaml`](test/sim_config.yaml).

## Known Issues
Currently, we have not found any known functional issues with this IP core. If you encounter any problems or bugs, please report them by opening an issue in this repository.

## License
All hardware designs, RTL sources, constraints, and scripts in this repository are licensed under the Solderpad Hardware License, Version 2.1 (`Apache-2.0 WITH SHL-2.1`).

- See [LICENSE.SHL-2.1](LICENSE.SHL-2.1) for the Solderpad Hardware License v2.1 terms.
- See [LICENSE](LICENSE) for the underlying Apache License, Version 2.0 terms.

At your option, you may also treat this work as licensed under the standard Apache License, Version 2.0.

## Contributing
Contributions are welcome! If you find any issues or have suggestions for improvements, please open an issue or submit a pull request.
