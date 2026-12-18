# Changes of HSF3-FPFMA-PIPE

## v0.7, Dec 18, 2026
Breaking change: Added mixed-precision support by replacing `EXPONENT_WIDTH` and `MANTISSA_WIDTH` with separate multiplier (`MUL_EXPONENT_WIDTH`, `MUL_MANTISSA_WIDTH`) and accumulator (`ACC_EXPONENT_WIDTH`, `ACC_MANTISSA_WIDTH`) parameters.
Setting `MUL_* == ACC_*` produces the same logic as before.

- Added shared width calculation functions in the typedef package and custom-named typedef macros.
- Updated the testbench and reference model with mixed-precision cases.
- Updated stage I (Preproc) product exponent summation to convert between multiplier and accumulator biases without 32-bit shift overflow up to 32-bit exponents.
- Optimized stage III (AALU) for widening formats by splitting the constant-zero lower padded bits out of the dual adders into a small incrementer and zero-detect carry.

## v0.6, Dec 15, 2026
Added configurable 5 to 10-stage pipeline latency (`LATENCY` and `MANUAL_SLICE`) so latency and fMax can be traded off for FPGA and ASIC targets.

- Replaced intermediate skid buffers with plain clock-enabled DFFs driven by a shared pipeline enable and a valid shift register, keeping a single skid buffer at the output to reduce area and control sets.
- Split each of the five pipeline stages into two combinational sub-stages with optional intra-stage registers. `LATENCY = 6..10` slices stages automatically (`MALU`, `Renorm`, `AALU`, `Preproc`, `RndPack`), or `MANUAL_SLICE` can override the 5-bit mask directly.
- Folded the alignment anchor offset into stage I product exponent summation to remove extra constant adders in stage II (MALU).
- Added variable-latency and manual-slice cases to the Cocotb regression suite.

## v0.5, Dec 13, 2026
Added optional Denormals Are Zero (DAZ) / Flush-to-Zero (FTZ) mode (`EN_DAZ_FTZ_MODE`) to reduce area and improve fMax when subnormal numbers are not needed:
- Stage I (Preproc): mask subnormal inputs to signed zero before special-value classification and bypass subnormal leading-zero counting, left-shifting, and exponent extraction.
- Stage IV (Renorm): remove the subnormal exponent-limit path, shrink the coarse window groups, and pass the normalized exponent directly to stage V.
- Stage V (Round and Pack): flush non-zero results with exponent `< 1` to signed zero before rounding, keeping IEEE 754 signed-zero behavior for exact cancellation and bypass paths.
- Verification: added DAZ/FTZ support to the testbench, reference model, and regression cases.

Added ASIC synthesis evaluation support via FuseSoC and Synopsys Design Compiler:
- Added a `synth_dc` target (`design_compiler` backend) in `proj/hsf3_fpfma_pipe.core` and a generic synthesis script (`proj/scripts/dc/synth.tcl`) supporting automatic FuseSoC parameter extraction, `compile_ultra` synthesis, and per-stage timing/area/power reporting.
- Added 16nm evaluation constraints (`proj/constraints/asic_eval/tcbn16/eval_timing_constraint_16nm.sdc`).

## Dec 13, 2026
Applied architecture optimizations to stage II (MALU) and stage III (AALU):
- Pre-aligned operand `C` in stage II (MALU) in parallel with mantissa multiplication, so only operand `C` is shifted while the product stays fixed. This removes the alignment shifter, operand swap mux, and magnitude comparator from stage III (AALU) and relieves its timing pressure.
- Replaced the full-width alignment shifter with a narrow-input jam shifter for operand `C`, expanding stage widths gradually from the narrow input width and limiting sticky-bit reduction to the input bits to reduce area and improve fMax.
- Used dual parallel low-bit adders (`carry_in = 0/1`) in stage III (AALU) along with a `+1/-1` adjustment on the upper bits of `C` to shorten the add/subtract path, keeping the two adders' input logic symmetric so synthesis tools can merge shared logic.

## Dec 12, 2026
Applied the following area and timing optimizations:
- Moved exact zero determination from stage III (AALU) to stage IV (Renorm), reusing the coarse shifter's leading-nonzero flag instead of a dedicated comparator and tail-zero check, reducing area.
- Narrowed the bypass output mux in stage III (AALU) to only the lower mantissa bits and forwarded the upper bits directly, saving area and shortening the adder output path.
- Propagated NaN and Inf bypass flags from stage I (Preproc) through the pipeline and replaced the final-stage boundary value detector in stage V (Round and Pack) with simple flag logic, reducing area and removing post-mux classification delay from the output exception path.

## Dec 10, 2026
Replaced the Xcelium-only Makefile with a Pytest-driven verification and static lint suite (`test/`) built on FuseSoC, Edalize Flow API, and Cocotb 2.0, supporting Verilator (default), Cadence Xcelium, and Synopsys VCS, along with Slang, Verilator, and Verible static linting and GitHub Actions CI.

We've migrated from the MIT License to the **SHL-2.1 License**!

Don't worry, SHL-2.1 is a hardware-focused license based on Apache License 2.0, designed to remain just as permissive as the MIT License while addressing the specific needs of hardware design.

For more details, please refer to the [License](README.md#license) section.

## Dec 7, 2026
Added a new boolean parameter (`EN_LAST_CTRL_PIPE`) to optionally enable control-signal registers in the last pipeline stage.
This increases area slightly but breaks the combinational `READY` path, improving timing in cascaded computation module chains.

## PM, Nov 25, 2026
Use new exact zero determination logic.
The AALU checks only higher-bit equality and all-zero on the product's lower bits for exact zero determination. This avoids a large comparator and reduces area.

Stage IV (Renorm) now finds the leading nonzero group and computes the exponent limit in parallel.
It selects the coarse window directly by group index and resolves the fine offset separately. This removes the full leading-zero count and scaling carry chain from the coarse window selection path, improving fMax.

## AM, Nov 25, 2026
Use new jam right shifter to optimize fMax.
This new jam shifter generates the sticky bit in parallel alongside the radix-N right shifter, removing the serial sticky-bit reduction from the critical path.

## Nov 24, 2026
- Moved mantissa multiplication to stage II (MALU). Stage I (Preproc) detects special values and normalizes subnormal inputs; stage II compares the raw product exponent and the exponent of `C` to determine the alignment shift in parallel with multiplication.
- Merged the alignment shifters into one radix-4 right shifter in stage III (AALU), so stage II can forward the narrow, unaligned mantissa of `C`. For close exponents, a fixed-slice magnitude comparison runs alongside the shift so the adder can negate the smaller operand in place for subtraction.
- Split result renormalization across two stages: stage IV (Renorm) selects a coarse window and saves a sticky bit; stage V (Round and Pack) uses a 3-bit offset to extract the mantissa and complete the GRS bits before rounding.