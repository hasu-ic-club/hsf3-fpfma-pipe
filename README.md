# HSF3 Pipelined Floating Point Fused Multiply-Adder (FPFMA-PIPE)

[![License: MIT](https://img.shields.io/badge/License-SHL--2.1-blue.svg)](LICENSE)
[![Language: SystemVerilog](https://img.shields.io/badge/Language-SystemVerilog-informational.svg)](proj)
[![Package Manager: FuseSoC](https://img.shields.io/badge/Package%20Manager-FuseSoC-success.svg)](https://github.com/olofk/fusesoc)
[![CI Lint & Sim](https://github.com/hasu-ic-club/hsf3-fpfma-pipe/actions/workflows/ci-lint-sim-verilator.yml/badge.svg)](https://github.com/hasu-ic-club/hsf3-fpfma-pipe/actions/workflows/ci-lint-sim-verilator.yml)

HSF3 is a pipelined parameterized ANY-precision floating point fused multiply-adder designed for high-performance computing applications.
It can be configured to support various floating point formats by adjusting the parameters for exponent and mantissa widths.

This IP is pipelined to achieve high throughput, making it suitable for applications requiring fast floating point arithmetic operations.

## Recent Updates

### Dec 13, 2026
Applied architecture optimizations to stage II (MALU) and stage III (AALU):
- Pre-aligned operand `C` in stage II (MALU) in parallel with mantissa multiplication (`hsf3_cmul`), so only operand `C` is shifted while the product stays fixed. This removes the alignment shifter, operand swap mux, and magnitude comparator from stage III (AALU) and relieves its timing pressure.
- Replaced `hsf3_jam_rshift` with a new narrow-input jam shifter (`hsf3_narrow_jam_rshift`) for aligning operand `C`, expanding stage widths gradually from the narrow input width and limiting sticky-bit reduction to the input bits to reduce area and improve fMax.
- Used dual parallel low-bit adders (`hsf3_cadder` with `carry_in = 0/1`) in stage III (AALU) along with a `+1/-1` adjustment on the upper bits of `C` to shorten the add/subtract path, while keeping the two adders' input logic symmetric so synthesis tools can merge shared logic.

### Dec 12, 2026
Applied following area and timing optimizations:
- Moved exact zero determination from stage III (AALU) to stage IV (Renorm), reusing the coarse shifter's leading-nonzero (`lead_valid`) flag instead of a dedicated comparator and tail-zero check, reducing area.
- Narrowed the bypass output mux in stage III (AALU) to only the lower `MANTISSA_WIDTH` bits of the mantissa sum and forwarded the upper bits directly, saving area and shortening the adder output path.
- Propagated NaN and Inf bypass flags from stage I (Preproc) through the pipeline and replaced the final-stage boundary value detector (`hsf3_bvd`) in stage V (Round and Pack) with simple flag logic, reducing area and removing the post-mux classification delay from the output exception path.

### Dec 10, 2026
Replaced the Xcelium-only Makefile with a Pytest-driven verification and static lint suite (`test/`) built on **FuseSoC + Edalize Flow API + Cocotb 2.0**, supporting **Verilator** (default), **Cadence Xcelium**, and **Synopsys VCS**, along with **Slang / Verilator / Verible** static linting and GitHub Actions CI.

We've migrated from the MIT License to the **SHL-2.1 License**!

Don't worry, SHL-2.1 is a hardware-focused license based on Apache License 2.0, designed to remain just as permissive as the MIT License while addressing the specific needs of hardware design.

For more details, please refer to the [License](#license) section.

### Dec 7, 2026
Added a new boolean parameter (`EN_LAST_CTRL_PIPE`) to optionally enable control-signal registers in the last pipeline stage.
This increases area slightly but breaks the combinational `READY` path, improving timing in cascaded computation module chains.

### PM, Nov 25, 2026
Use new exact zero determination logic.
The AALU checks only higher-bit equality and all-zero on the product's lower bits for exact zero determination. This avoids a large comparator and reduces area.

Stage IV (Renorm) now finds the leading nonzero group and computes the exponent limit in parallel.
It selects the coarse window directly by group index and resolves the fine offset separately. This removes the full leading-zero count and scaling carry chain from the coarse window selection path, improving fMax.

### AM, Nov 25, 2026
Use new jam right shifter to optimize fMax.
This new jam shifter generates the sticky bit in parallel alongside the radix-N right shifter, removing the serial sticky-bit reduction from the critical path.

### Nov 24, 2026
- Moved mantissa multiplication to stage II (MALU). Stage I (Preproc) detects special values and normalizes subnormal inputs; stage II compares the raw product exponent and the exponent of `C` to determine the alignment shift in parallel with multiplication.
- Merged the alignment shifters into one radix-4 right shifter in stage III (AALU), so stage II can forward the narrow, unaligned mantissa of `C`. For close exponents, a fixed-slice magnitude comparison runs alongside the shift so the adder can negate the smaller operand in place for subtraction.
- Split result renormalization across two stages: stage IV (Renorm) selects a coarse window and saves a sticky bit; stage V (Round and Pack) uses a 3-bit offset to extract the mantissa and complete the GRS bits before rounding.

## Features
- Fully pipelined architecture with II = 1
- Parameterized exponent and mantissa widths (`EXPONENT_WIDTH`: 1–32, `MANTISSA_WIDTH`: 1–128)
- Parameterized IEEE 754 rounding modes (`FP_ROUND_MODE`):
  - Round to Nearest, Ties to Even (`0`)
  - Round Toward Zero (`1`)
  - Round Toward Positive Infinity (`2`)
  - Round Toward Negative Infinity (`3`)
- Optional last-stage control pipeline registers (`EN_LAST_CTRL_PIPE`) to break `READY` timing paths
- Full IEEE 754 exception handling for NaN, Infinity, signed zeros, and subnormal operands/results
- Multi-simulator Cocotb verification (Verilator, Cadence Xcelium, Synopsys VCS) and multi-tool static lint (Slang, Verilator, Verible)

## Getting Started

### Environment Requirements
This IP is organized with [FuseSoC](https://github.com/olofk/fusesoc) and verified using **Pytest + FuseSoC + Edalize + Cocotb 2.0** (requires Python `>= 3.10`).

Install the Python environment with `uv` (recommended) or `pip`:

```bash
# Recommended: uv
uv sync

# Or standard pip inside a virtual environment
pip install -e .
```

External EDA tools expected on `PATH`:
- **Simulation**: `verilator` (default, `>= 5.x`), `xrun` (Cadence Xcelium), `vcs` (Synopsys VCS)
- **Static Lint**: `slang`, `verilator`, `verible-verilog-lint` (missing linters are automatically skipped)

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
| `--lint-tools` | `slang,verilator,verible` | Comma-separated linters enabled for `test/test_lint.py` |
| `--sim-config` | `test/sim_config.yaml` | Path to global simulation config YAML |
| `--cases` | `proj/tb/cases.yaml` | Comma-separated path(s) to custom `cases.yaml` manifest(s) |

### Standalone Execution via FuseSoC

You can also invoke the `lint` or `sim` targets directly through FuseSoC for arbitrary parameter combinations:

```bash
# Static Verilator lint
uv run fusesoc --config=fusesoc.conf run --target=lint hasunosora:arith:fpfma_pipe

# Standalone Cocotb simulation with Verilator
PYTHONPATH=proj/tb:test \
  uv run fusesoc --config=fusesoc.conf run --target=sim hasunosora:arith:fpfma_pipe \
  --tool=verilator --EXPONENT_WIDTH=8 --MANTISSA_WIDTH=23 --FP_ROUND_MODE=0 --EN_LAST_CTRL_PIPE=0
```

#### Core Parameters (`sim` Target)

| Parameter | Default | Description |
| --- | --- | --- |
| `EXPONENT_WIDTH` | `8` | Exponent bit width (1–32) |
| `MANTISSA_WIDTH` | `23` | Mantissa bit width (1–128) |
| `FP_ROUND_MODE` | `0` | `0`: RNE (ties to even), `1`: RTZ, `2`: RTP (+inf), `3`: RTN (-inf) |
| `EN_LAST_CTRL_PIPE` | `0` | `0`: disabled, `1`: enable control-signal registers in the final pipeline stage |

## Testing

The regression manifest [`proj/tb/cases.yaml`](proj/tb/cases.yaml) covers **37 configurations**:
- **9 formats × 4 rounding modes**: FP64 (`11:52`), FP32 (`8:23`), FP16 (`5:10`), BF16 (`8:7`), FP8 E4M3 (`4:3`), FP8 E5M2 (`5:2`), FP4 E2M1 (`2:1`), `E=1` edge (`1:3`), and `M=1` edge (`3:1`)
- **Last-stage control pipe**: `fp32_rne_last_ctrl_pipe` (`EXPONENT_WIDTH=8`, `MANTISSA_WIDTH=23`, `FP_ROUND_MODE=0`, `EN_LAST_CTRL_PIPE=1`)

Each configuration runs the same 5 Cocotb tests in [`proj/tb/cocotb_hsf3_fpfma_pipe.py`](proj/tb/cocotb_hsf3_fpfma_pipe.py) against the arbitrary-precision Python reference model [`proj/tb/floating_point.py`](proj/tb/floating_point.py):

| Test Function | Description |
| --- | --- |
| `directed_extremes` | Checks signed zeros, NaNs, infinities, subnormal boundaries, exact cancellation, overflow rescue, rounding midpoints, and alignment shift-jam boundaries. |
| `random_binary` | Generates uniform random operand bit patterns across the entire encoding space, including special values. |
| `random_finite` | Generates finite operands biased toward boundary exponents, near-cancellation, and alignment boundaries, with input gaps (`0.85`) and output backpressure (`0.70`). |
| `exhaustive_small_width` | Checks every ordered triple of operand encodings for small formats up to `exhaustive_bits` total width (default `5` bits, covering `fp4_e2m1`, `e1m3`, and `e3m1`). |
| `flow_control` | Verifies exact pipeline latency and II = 1 streaming, stall stability and full-capacity buffering under output backpressure (accounting for `EN_LAST_CTRL_PIPE`), and mid-flight reset flushing. |

Stimulus profiles (`quick`: 200 random vectors, `default`: 2000, `long`: 100000), `seed`, `reset_cycles`, `clk_period_ns`, `exhaustive_bits`, `max_stall_cycles`, and `min_drain_cycles` are configured in [`test/sim_config.yaml`](test/sim_config.yaml).

## Known Issues
Currently, we have not found any known functional issues with this IP core. If you encounter any problems or bugs, please report them by opening an issue in this repository.

The pipeline stage partitioning and fMax of the current design still need optimization.

## License
All hardware designs, RTL sources, constraints, and scripts in this repository are licensed under the Solderpad Hardware License, Version 2.1 (`Apache-2.0 WITH SHL-2.1`).

- See [LICENSE.SHL-2.1](LICENSE.SHL-2.1) for the Solderpad Hardware License v2.1 terms.
- See [LICENSE](LICENSE) for the underlying Apache License, Version 2.0 terms.

At your option, you may also treat this work as licensed under the standard Apache License, Version 2.0.

## Contributing
Contributions are welcome! If you find any issues or have suggestions for improvements, please open an issue or submit a pull request.
