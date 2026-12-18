# Synthesis Evaluation Results

This document records the post-synthesis sweep for `hsf3_fpfma_pipe` (`v0.6` same-precision, `v0.7` mixed-precision):
- Same-Precision Formats (`v0.6`): `FP32` (`E=8, M=23`), `BF16` (`E=8, M=7`), `FP8 E4M3` (`E=4, M=3`)
- Mixed-Precision Formats (`v0.7`): `BF16×BF16+FP32` (`MUL: E=8, M=7; ACC: E=8, M=23`), `FP8 E4M3×FP8 E4M3+BF16` (`MUL: E=4, M=3; ACC: E=8, M=7`)
- Pipeline Latencies: `LATENCY = 5, 6, 7, 8, 9, 10` (`MANUAL_SLICE = 0`)
- Subnormal Handling: `EN_DAZ_FTZ_MODE = 0` (full IEEE 754) and `EN_DAZ_FTZ_MODE = 1` (DAZ/FTZ)
- Fixed Parameters: `FP_ROUND_MODE = 0` (RNE), `EN_LAST_CTRL_PIPE = 0`, `II = 1`

## FPGA

Post-synthesis estimates from Synplify (`W-2024.09`) targeting Xilinx Kintex UltraScale+ `XCKU5P-FFVA676-1-E` (`disable_io_insertion = true`, [`eval_timing_constraint.sdc`](proj/constraints/fpga_eval/eval_timing_constraint.sdc)).

- Values in `LUTs` are shown as `unpacked (packed Total LUTs)` as reported by Synplify.
- For `FP32` (`2 DSP48E2`), fabric stages exceed 500 MHz by 9 cycles and `Est. fMax` is bounded by the `DSP48E2` cascade path (`P -> C`).
- For `BF16`, `FP8 E4M3`, `BF16×BF16+FP32`, and `FP8 E4M3×FP8 E4M3+BF16` (`1 DSP48E2`), `Est. fMax` is bounded by the single-DSP output path (`DSP48E2.P -> AALU`).

### FP32 (`E=8, M=23`)

| Configuration | `EN_DAZ_FTZ_MODE` | Latency | Constraint | II | LUTs | FFs | DSP48 | Est. fMax |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| FP32 RNE (IEEE 754) | `0` | 5 cycles | 350 MHz | 1 | 1380 (1197) | 433 | 2 | 277.1 MHz |
| FP32 RNE (IEEE 754) | `0` | 6 cycles | 400 MHz | 1 | 1474 (1360) | 493 | 2 | 402.7 MHz |
| FP32 RNE (IEEE 754) | `0` | 7 cycles | 450 MHz | 1 | 1522 (1399) | 601 | 2 | 421.8 MHz |
| FP32 RNE (IEEE 754) | `0` | 8 cycles | 450 MHz | 1 | 1385 (1205) | 712 | 2 | 407.2 MHz |
| FP32 RNE (IEEE 754) | `0` | 9 cycles | 500 MHz | 1 | 1422 (1303) | 782 | 2 | 497.5 MHz |
| FP32 RNE (IEEE 754) | `0` | 10 cycles | 500 MHz | 1 | 1324 (1205) | 770 | 2 | 497.5 MHz |
| FP32 RNE (DAZ/FTZ) | `1` | 5 cycles | 400 MHz | 1 | 1037 (981) | 379 | 2 | 434.0 MHz |
| FP32 RNE (DAZ/FTZ) | `1` | 6 cycles | 450 MHz | 1 | 1053 (960) | 496 | 2 | 445.1 MHz |
| FP32 RNE (DAZ/FTZ) | `1` | 7 cycles | 480 MHz | 1 | 1045 (960) | 554 | 2 | 470.6 MHz |
| FP32 RNE (DAZ/FTZ) | `1` | 8 cycles | 500 MHz | 1 | 1052 (955) | 629 | 2 | 509.7 MHz |
| FP32 RNE (DAZ/FTZ) | `1` | 9 cycles | 520 MHz | 1 | 1067 (978) | 662 | 2 | 538.8 MHz |
| FP32 RNE (DAZ/FTZ) | `1` | 10 cycles | 520 MHz | 1 | 1035 (951) | 694 | 2 | 531.2 MHz |

### BF16 (`E=8, M=7`)

| Configuration | `EN_DAZ_FTZ_MODE` | Latency | Constraint | II | LUTs | FFs | DSP48 | Est. fMax |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| BF16 RNE (IEEE 754) | `0` | 5 cycles | 420 MHz | 1 | 540 (482) | 200 | 1 | 388.0 MHz |
| BF16 RNE (IEEE 754) | `0` | 6 cycles | 450 MHz | 1 | 568 (505) | 248 | 1 | 380.3 MHz |
| BF16 RNE (IEEE 754) | `0` | 7 cycles | 450 MHz | 1 | 544 (483) | 261 | 1 | 387.9 MHz |
| BF16 RNE (IEEE 754) | `0` | 8 cycles | 500 MHz | 1 | 580 (505) | 345 | 1 | 457.9 MHz |
| BF16 RNE (IEEE 754) | `0` | 9 cycles | 500 MHz | 1 | 588 (498) | 377 | 1 | 455.4 MHz |
| BF16 RNE (IEEE 754) | `0` | 10 cycles | 500 MHz | 1 | 611 (511) | 396 | 1 | 452.6 MHz |
| BF16 RNE (DAZ/FTZ) | `1` | 5 cycles | 450 MHz | 1 | 454 (396) | 217 | 1 | 399.2 MHz |
| BF16 RNE (DAZ/FTZ) | `1` | 6 cycles | 450 MHz | 1 | 420 (367) | 249 | 1 | 392.1 MHz |
| BF16 RNE (DAZ/FTZ) | `1` | 7 cycles | 450 MHz | 1 | 435 (373) | 262 | 1 | 394.1 MHz |
| BF16 RNE (DAZ/FTZ) | `1` | 8 cycles | 500 MHz | 1 | 402 (334) | 304 | 1 | 464.6 MHz |
| BF16 RNE (DAZ/FTZ) | `1` | 9 cycles | 500 MHz | 1 | 394 (340) | 353 | 1 | 470.6 MHz |
| BF16 RNE (DAZ/FTZ) | `1` | 10 cycles | 500 MHz | 1 | 389 (341) | 379 | 1 | 453.7 MHz |

### FP8 E4M3 (`E=4, M=3`)

| Configuration | `EN_DAZ_FTZ_MODE` | Latency | Constraint | II | LUTs | FFs | DSP48 | Est. fMax |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| FP8 E4M3 RNE (IEEE 754) | `0` | 5 cycles | 500 MHz | 1 | 266 (240) | 127 | 1 | 478.0 MHz |
| FP8 E4M3 RNE (IEEE 754) | `0` | 6 cycles | 550 MHz | 1 | 253 (233) | 139 | 1 | 522.3 MHz |
| FP8 E4M3 RNE (IEEE 754) | `0` | 7 cycles | 550 MHz | 1 | 293 (264) | 209 | 1 | 500.0 MHz |
| FP8 E4M3 RNE (IEEE 754) | `0` | 8 cycles | 550 MHz | 1 | 302 (267) | 228 | 1 | 479.0 MHz |
| FP8 E4M3 RNE (IEEE 754) | `0` | 9 cycles | 550 MHz | 1 | 319 (284) | 266 | 1 | 477.7 MHz |
| FP8 E4M3 RNE (IEEE 754) | `0` | 10 cycles | 550 MHz | 1 | 316 (285) | 284 | 1 | 475.0 MHz |
| FP8 E4M3 RNE (DAZ/FTZ) | `1` | 5 cycles | 500 MHz | 1 | 239 (212) | 120 | 1 | 465.7 MHz |
| FP8 E4M3 RNE (DAZ/FTZ) | `1` | 6 cycles | 550 MHz | 1 | 240 (208) | 154 | 1 | 509.2 MHz |
| FP8 E4M3 RNE (DAZ/FTZ) | `1` | 7 cycles | 550 MHz | 1 | 220 (205) | 160 | 1 | 510.0 MHz |
| FP8 E4M3 RNE (DAZ/FTZ) | `1` | 8 cycles | 550 MHz | 1 | 220 (200) | 183 | 1 | 478.5 MHz |
| FP8 E4M3 RNE (DAZ/FTZ) | `1` | 9 cycles | 550 MHz | 1 | 225 (204) | 212 | 1 | 475.2 MHz |
| FP8 E4M3 RNE (DAZ/FTZ) | `1` | 10 cycles | 550 MHz | 1 | 220 (203) | 230 | 1 | 472.7 MHz |

### BF16×BF16+FP32 (`MUL: E=8, M=7; ACC: E=8, M=23`)

| Configuration | `EN_DAZ_FTZ_MODE` | Latency | Constraint | II | LUTs | FFs | DSP48 | Est. fMax |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| BF16×BF16+FP32 RNE (IEEE 754) | `0` | 5 cycles | 400 MHz | 1 | 1102 (973) | 284 | 1 | 363.2 MHz |
| BF16×BF16+FP32 RNE (IEEE 754) | `0` | 6 cycles | 450 MHz | 1 | 1077 (991) | 351 | 1 | 371.4 MHz |
| BF16×BF16+FP32 RNE (IEEE 754) | `0` | 7 cycles | 480 MHz | 1 | 965 (886) | 429 | 1 | 370.3 MHz |
| BF16×BF16+FP32 RNE (IEEE 754) | `0` | 8 cycles | 500 MHz | 1 | 991 (908) | 509 | 1 | 408.2 MHz |
| BF16×BF16+FP32 RNE (IEEE 754) | `0` | 9 cycles | 520 MHz | 1 | 1075 (954) | 597 | 1 | 434.5 MHz |
| BF16×BF16+FP32 RNE (IEEE 754) | `0` | 10 cycles | 520 MHz | 1 | 970 (874) | 604 | 1 | 446.1 MHz |
| BF16×BF16+FP32 RNE (DAZ/FTZ) | `1` | 5 cycles | 420 MHz | 1 | 847 (768) | 290 | 1 | 362.3 MHz |
| BF16×BF16+FP32 RNE (DAZ/FTZ) | `1` | 6 cycles | 450 MHz | 1 | 779 (699) | 371 | 1 | 356.6 MHz |
| BF16×BF16+FP32 RNE (DAZ/FTZ) | `1` | 7 cycles | 450 MHz | 1 | 771 (675) | 419 | 1 | 364.7 MHz |
| BF16×BF16+FP32 RNE (DAZ/FTZ) | `1` | 8 cycles | 520 MHz | 1 | 820 (704) | 497 | 1 | 421.6 MHz |
| BF16×BF16+FP32 RNE (DAZ/FTZ) | `1` | 9 cycles | 520 MHz | 1 | 772 (685) | 557 | 1 | 415.8 MHz |
| BF16×BF16+FP32 RNE (DAZ/FTZ) | `1` | 10 cycles | 520 MHz | 1 | 781 (698) | 592 | 1 | 430.1 MHz |

### FP8 E4M3×FP8 E4M3+BF16 (`MUL: E=4, M=3; ACC: E=8, M=7`)

| Configuration | `EN_DAZ_FTZ_MODE` | Latency | Constraint | II | LUTs | FFs | DSP48 | Est. fMax |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| FP8 E4M3×FP8 E4M3+BF16 RNE (IEEE 754) | `0` | 5 cycles | 450 MHz | 1 | 469 (409) | 172 | 1 | 400.5 MHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (IEEE 754) | `0` | 6 cycles | 500 MHz | 1 | 470 (416) | 199 | 1 | 393.3 MHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (IEEE 754) | `0` | 7 cycles | 500 MHz | 1 | 463 (418) | 239 | 1 | 401.1 MHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (IEEE 754) | `0` | 8 cycles | 520 MHz | 1 | 464 (415) | 286 | 1 | 494.6 MHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (IEEE 754) | `0` | 9 cycles | 520 MHz | 1 | 487 (433) | 340 | 1 | 481.8 MHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (IEEE 754) | `0` | 10 cycles | 520 MHz | 1 | 438 (392) | 348 | 1 | 484.4 MHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (DAZ/FTZ) | `1` | 5 cycles | 450 MHz | 1 | 374 (333) | 196 | 1 | 398.5 MHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (DAZ/FTZ) | `1` | 6 cycles | 480 MHz | 1 | 351 (315) | 187 | 1 | 387.1 MHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (DAZ/FTZ) | `1` | 7 cycles | 480 MHz | 1 | 390 (352) | 253 | 1 | 393.4 MHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (DAZ/FTZ) | `1` | 8 cycles | 520 MHz | 1 | 363 (325) | 269 | 1 | 472.6 MHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (DAZ/FTZ) | `1` | 9 cycles | 520 MHz | 1 | 406 (362) | 312 | 1 | 473.9 MHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (DAZ/FTZ) | `1` | 10 cycles | 520 MHz | 1 | 358 (324) | 324 | 1 | 483.3 MHz |

## ASIC

Post-synthesis estimates from Synopsys Design Compiler (`O-2018.06-SP1`, `compile_ultra` at `LATENCY = 5`; `compile_ultra -retime` with `DC_RETIME_MODE = cmul` and `DC_GATE_CLOCK = 0` at `LATENCY = 6..10`) targeting the TSMC 16FFC standard cell library (`tcbn16ffcllbwp16p90`, `TT`, `0.8 V`, `85 °C`, CCS, `ZeroWireload`, `50 ps` setup uncertainty, `15%` I/O delay, [`eval_timing_constraint_16nm.sdc`](proj/constraints/asic_eval/tcbn16/eval_timing_constraint_16nm.sdc)).

- Gate equivalents (`kGE`) are normalized to `ND2D1BWP16P90` (`0.20736 μm²`).
- `Est. Power` is evaluated at each row's constrained clock frequency with default switching activity.
- `Est. fMax` includes `50 ps` setup clock uncertainty.

### FP32 (`E=8, M=23`)

| Configuration | `EN_DAZ_FTZ_MODE` | Latency | Constraint | II | Cell Area (μm²) | Gate Equiv. (kGE) | FFs | Est. Power (mW) | Est. fMax |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| FP32 RNE (IEEE 754) | `0` | 5 cycles | 2.00 GHz | 1 | 2953.0 | 14.24 | 420 | 6.64 | 1.75 GHz |
| FP32 RNE (IEEE 754) | `0` | 6 cycles | 2.08 GHz | 1 | 3133.1 | 15.11 | 673 | 8.19 | 1.86 GHz |
| FP32 RNE (IEEE 754) | `0` | 7 cycles | 2.22 GHz | 1 | 3601.2 | 17.37 | 844 | 10.54 | 1.95 GHz |
| FP32 RNE (IEEE 754) | `0` | 8 cycles | 2.22 GHz | 1 | 3435.9 | 16.57 | 766 | 10.03 | 1.86 GHz |
| FP32 RNE (IEEE 754) | `0` | 9 cycles | 2.33 GHz | 1 | 3868.8 | 18.66 | 1120 | 12.57 | 1.97 GHz |
| FP32 RNE (IEEE 754) | `0` | 10 cycles | 2.50 GHz | 1 | 3796.7 | 18.31 | 1188 | 13.44 | 2.13 GHz |
| FP32 RNE (DAZ/FTZ) | `1` | 5 cycles | 2.00 GHz | 1 | 2649.4 | 12.78 | 419 | 6.25 | 1.76 GHz |
| FP32 RNE (DAZ/FTZ) | `1` | 6 cycles | 2.22 GHz | 1 | 3413.4 | 16.46 | 768 | 10.40 | 1.98 GHz |
| FP32 RNE (DAZ/FTZ) | `1` | 7 cycles | 2.22 GHz | 1 | 3367.6 | 16.24 | 904 | 10.46 | 2.00 GHz |
| FP32 RNE (DAZ/FTZ) | `1` | 8 cycles | 2.50 GHz | 1 | 3547.6 | 17.11 | 1000 | 12.72 | 1.97 GHz |
| FP32 RNE (DAZ/FTZ) | `1` | 9 cycles | 2.50 GHz | 1 | 3766.3 | 18.16 | 1098 | 13.80 | 1.99 GHz |
| FP32 RNE (DAZ/FTZ) | `1` | 10 cycles | 2.63 GHz | 1 | 3620.4 | 17.46 | 1209 | 14.44 | 2.09 GHz |

### BF16 (`E=8, M=7`)

| Configuration | `EN_DAZ_FTZ_MODE` | Latency | Constraint | II | Cell Area (μm²) | Gate Equiv. (kGE) | FFs | Est. Power (mW) | Est. fMax |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| BF16 RNE (IEEE 754) | `0` | 5 cycles | 2.63 GHz | 1 | 1006.0 | 4.85 | 212 | 2.85 | 2.51 GHz |
| BF16 RNE (IEEE 754) | `0` | 6 cycles | 2.78 GHz | 1 | 1024.9 | 4.94 | 265 | 3.35 | 2.61 GHz |
| BF16 RNE (IEEE 754) | `0` | 7 cycles | 2.86 GHz | 1 | 1114.9 | 5.38 | 328 | 3.95 | 2.65 GHz |
| BF16 RNE (IEEE 754) | `0` | 8 cycles | 2.94 GHz | 1 | 1202.0 | 5.80 | 370 | 4.55 | 2.66 GHz |
| BF16 RNE (IEEE 754) | `0` | 9 cycles | 3.03 GHz | 1 | 1290.7 | 6.22 | 441 | 5.26 | 2.66 GHz |
| BF16 RNE (IEEE 754) | `0` | 10 cycles | 3.12 GHz | 1 | 1295.7 | 6.25 | 466 | 5.50 | 2.63 GHz |
| BF16 RNE (DAZ/FTZ) | `1` | 5 cycles | 2.78 GHz | 1 | 878.7 | 4.24 | 211 | 2.86 | 2.52 GHz |
| BF16 RNE (DAZ/FTZ) | `1` | 6 cycles | 2.94 GHz | 1 | 940.8 | 4.54 | 261 | 3.45 | 2.58 GHz |
| BF16 RNE (DAZ/FTZ) | `1` | 7 cycles | 3.03 GHz | 1 | 1029.9 | 4.97 | 333 | 4.19 | 2.65 GHz |
| BF16 RNE (DAZ/FTZ) | `1` | 8 cycles | 3.12 GHz | 1 | 1071.4 | 5.17 | 368 | 4.63 | 2.63 GHz |
| BF16 RNE (DAZ/FTZ) | `1` | 9 cycles | 3.23 GHz | 1 | 1159.0 | 5.59 | 425 | 5.31 | 2.65 GHz |
| BF16 RNE (DAZ/FTZ) | `1` | 10 cycles | 3.33 GHz | 1 | 1205.7 | 5.81 | 454 | 5.90 | 2.64 GHz |

### FP8 E4M3 (`E=4, M=3`)

| Configuration | `EN_DAZ_FTZ_MODE` | Latency | Constraint | II | Cell Area (μm²) | Gate Equiv. (kGE) | FFs | Est. Power (mW) | Est. fMax |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| FP8 E4M3 RNE (IEEE 754) | `0` | 5 cycles | 3.33 GHz | 1 | 510.0 | 2.46 | 136 | 2.13 | 3.10 GHz |
| FP8 E4M3 RNE (IEEE 754) | `0` | 6 cycles | 3.45 GHz | 1 | 564.3 | 2.72 | 166 | 2.63 | 3.28 GHz |
| FP8 E4M3 RNE (IEEE 754) | `0` | 7 cycles | 3.57 GHz | 1 | 608.1 | 2.93 | 204 | 3.10 | 3.38 GHz |
| FP8 E4M3 RNE (IEEE 754) | `0` | 8 cycles | 3.70 GHz | 1 | 641.3 | 3.09 | 234 | 3.54 | 3.40 GHz |
| FP8 E4M3 RNE (IEEE 754) | `0` | 9 cycles | 3.85 GHz | 1 | 734.0 | 3.54 | 277 | 4.29 | 3.45 GHz |
| FP8 E4M3 RNE (IEEE 754) | `0` | 10 cycles | 4.00 GHz | 1 | 740.5 | 3.57 | 298 | 4.51 | 3.44 GHz |
| FP8 E4M3 RNE (DAZ/FTZ) | `1` | 5 cycles | 3.57 GHz | 1 | 439.9 | 2.12 | 129 | 2.12 | 3.17 GHz |
| FP8 E4M3 RNE (DAZ/FTZ) | `1` | 6 cycles | 3.70 GHz | 1 | 503.9 | 2.43 | 157 | 2.65 | 3.36 GHz |
| FP8 E4M3 RNE (DAZ/FTZ) | `1` | 7 cycles | 3.85 GHz | 1 | 534.7 | 2.58 | 192 | 3.10 | 3.34 GHz |
| FP8 E4M3 RNE (DAZ/FTZ) | `1` | 8 cycles | 4.00 GHz | 1 | 565.6 | 2.73 | 220 | 3.49 | 3.40 GHz |
| FP8 E4M3 RNE (DAZ/FTZ) | `1` | 9 cycles | 4.17 GHz | 1 | 615.5 | 2.97 | 252 | 3.99 | 3.40 GHz |
| FP8 E4M3 RNE (DAZ/FTZ) | `1` | 10 cycles | 4.35 GHz | 1 | 630.4 | 3.04 | 271 | 4.41 | 3.37 GHz |

### BF16×BF16+FP32 (`MUL: E=8, M=7; ACC: E=8, M=23`)

| Configuration | `EN_DAZ_FTZ_MODE` | Latency | Constraint | II | Cell Area (μm²) | Gate Equiv. (kGE) | FFs | Est. Power (mW) | Est. fMax |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| BF16×BF16+FP32 RNE (IEEE 754) | `0` | 5 cycles | 2.50 GHz | 1 | 1523.7 | 7.35 | 314 | 3.94 | 2.50 GHz |
| BF16×BF16+FP32 RNE (IEEE 754) | `0` | 6 cycles | 2.63 GHz | 1 | 1524.6 | 7.35 | 380 | 4.48 | 2.52 GHz |
| BF16×BF16+FP32 RNE (IEEE 754) | `0` | 7 cycles | 2.70 GHz | 1 | 1650.9 | 7.96 | 469 | 5.28 | 2.62 GHz |
| BF16×BF16+FP32 RNE (IEEE 754) | `0` | 8 cycles | 2.86 GHz | 1 | 1752.4 | 8.45 | 541 | 6.16 | 2.57 GHz |
| BF16×BF16+FP32 RNE (IEEE 754) | `0` | 9 cycles | 2.94 GHz | 1 | 1826.9 | 8.81 | 628 | 6.96 | 2.55 GHz |
| BF16×BF16+FP32 RNE (IEEE 754) | `0` | 10 cycles | 3.03 GHz | 1 | 1930.4 | 9.31 | 679 | 7.92 | 2.63 GHz |
| BF16×BF16+FP32 RNE (DAZ/FTZ) | `1` | 5 cycles | 2.63 GHz | 1 | 1365.8 | 6.59 | 313 | 4.05 | 2.53 GHz |
| BF16×BF16+FP32 RNE (DAZ/FTZ) | `1` | 6 cycles | 2.63 GHz | 1 | 1409.1 | 6.80 | 381 | 4.53 | 2.60 GHz |
| BF16×BF16+FP32 RNE (DAZ/FTZ) | `1` | 7 cycles | 2.78 GHz | 1 | 1479.3 | 7.13 | 464 | 5.24 | 2.58 GHz |
| BF16×BF16+FP32 RNE (DAZ/FTZ) | `1` | 8 cycles | 2.94 GHz | 1 | 1576.4 | 7.60 | 540 | 6.41 | 2.55 GHz |
| BF16×BF16+FP32 RNE (DAZ/FTZ) | `1` | 9 cycles | 3.03 GHz | 1 | 1674.5 | 8.08 | 609 | 6.97 | 2.58 GHz |
| BF16×BF16+FP32 RNE (DAZ/FTZ) | `1` | 10 cycles | 3.12 GHz | 1 | 1775.1 | 8.56 | 664 | 7.83 | 2.68 GHz |

### FP8 E4M3×FP8 E4M3+BF16 (`MUL: E=4, M=3; ACC: E=8, M=7`)

| Configuration | `EN_DAZ_FTZ_MODE` | Latency | Constraint | II | Cell Area (μm²) | Gate Equiv. (kGE) | FFs | Est. Power (mW) | Est. fMax |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| FP8 E4M3×FP8 E4M3+BF16 RNE (IEEE 754) | `0` | 5 cycles | 3.12 GHz | 1 | 735.2 | 3.55 | 183 | 2.59 | 2.99 GHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (IEEE 754) | `0` | 6 cycles | 3.33 GHz | 1 | 750.5 | 3.62 | 222 | 3.01 | 3.03 GHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (IEEE 754) | `0` | 7 cycles | 3.23 GHz | 1 | 801.6 | 3.87 | 272 | 3.25 | 3.20 GHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (IEEE 754) | `0` | 8 cycles | 3.33 GHz | 1 | 850.6 | 4.10 | 313 | 3.80 | 3.12 GHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (IEEE 754) | `0` | 9 cycles | 3.45 GHz | 1 | 941.8 | 4.54 | 365 | 4.43 | 3.14 GHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (IEEE 754) | `0` | 10 cycles | 3.57 GHz | 1 | 987.0 | 4.76 | 393 | 4.94 | 3.34 GHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (DAZ/FTZ) | `1` | 5 cycles | 3.12 GHz | 1 | 658.3 | 3.17 | 176 | 2.46 | 3.03 GHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (DAZ/FTZ) | `1` | 6 cycles | 3.23 GHz | 1 | 651.3 | 3.14 | 212 | 2.70 | 2.97 GHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (DAZ/FTZ) | `1` | 7 cycles | 3.33 GHz | 1 | 748.4 | 3.61 | 259 | 3.34 | 3.23 GHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (DAZ/FTZ) | `1` | 8 cycles | 3.45 GHz | 1 | 775.3 | 3.74 | 297 | 3.75 | 3.16 GHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (DAZ/FTZ) | `1` | 9 cycles | 3.57 GHz | 1 | 831.3 | 4.01 | 336 | 4.24 | 3.19 GHz |
| FP8 E4M3×FP8 E4M3+BF16 RNE (DAZ/FTZ) | `1` | 10 cycles | 3.70 GHz | 1 | 854.2 | 4.12 | 364 | 4.73 | 3.38 GHz |
