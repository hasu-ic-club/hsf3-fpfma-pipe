//+FHDR--------------------------------------------------------------------
// Copyright 2025-2026 Hasunosora IC Design Club
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
//
// Licensed under the Solderpad Hardware License v 2.1 (the "License");
// you may not use this file except in compliance with the License, or,
// at your option, the Apache License version 2.0.
// You may obtain a copy of the License at
// https://solderpad.org/licenses/SHL-2.1/
//-------------------------------------------------------------------------
// FILE NAME: hsf3_preproc.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 1.0
// VERSION DESCRIPTION: Introduce multi-stage Preproc architecture
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2026/11/23    First Edition
// 0.2        O. Tsusaki    2026/12/09    Fixed some lint problems
// 0.3        O. Tsusaki    2026/12/13    Add support for DAZ mode
// 1.0        O. Tsusaki    2026/12/15    Introduce multi-stage Preproc architecture.
//                                        We divided Preproc into 2 stages, S1 and S2.
//                                        S1 performs DAZ input masking, boundary and
//                                         special-value classification (folding bypass
//                                         results into the C datapath), hidden-bit
//                                         extension, and leading-zero counting (LZC).
//                                        S2 performs subnormal mantissa left-shifting,
//                                         real exponent extraction, and anchored
//                                         product exponent summation.
//                                        Internal signals are exported as S1 and S2 interfaces:
//                                        - For better performance, user can insert
//                                          a pipeline slice between S1 and S2 interfaces.
//                                        - For lower DFF usage or shorter latency,
//                                          user can connect S1 and S2 interfaces
//                                          name-by-name directly.
//-------------------------------------------------------------------------
// PURPOSE: Operand preprocessing unit (stage) for pipelined FMA
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME  RANGE           DESCRIPTION             DEFAULT VALUE
// EXPONENT_WIDTH  1-32            Exponent bit width      8
// MANTISSA_WIDTH  1-128           Mantissa bit width      23
// FP_ROUND_MODE   fp_round_mode_e Floating point rounding FP_ROUND_MODE_TIES_TO_EVEN
//                                 mode
// EN_DAZ_MODE     BOOL_FALSE/     Enable DAZ mode         BOOL_FALSE
//                 BOOL_TRUE
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hsf3_macros.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Operand preprocessing unit (stage) for pipelined FMA
module hsf3_preproc
import hsf3_typedef_pkg::*;
import hs_ifr_misc_typedefs_pkg::*;
#(
    parameter int             EXPONENT_WIDTH = 8,
    parameter int             MANTISSA_WIDTH = 23,
    parameter fp_round_mode_e FP_ROUND_MODE  = FP_ROUND_MODE_TIES_TO_EVEN,
    parameter bool_e          EN_DAZ_MODE    = BOOL_FALSE,
    `LP_MODULE int OP_WIDTH       = 1 + EXPONENT_WIDTH + MANTISSA_WIDTH,
    `LP_MODULE int LZC_WIDTH      = $clog2(MANTISSA_WIDTH + 1 + 1),
    `LP_MODULE int REXP_WIDTH     = hs_math_basic_pkg::max(EXPONENT_WIDTH, LZC_WIDTH) + 1,
    `LP_MODULE int REXP_SUM_WIDTH = REXP_WIDTH + 2
)
(
    // Input operands
    input  logic        [OP_WIDTH - 1:0]       op_a_in,
    input  logic        [OP_WIDTH - 1:0]       op_b_in,
    input  logic        [OP_WIDTH - 1:0]       op_c_in,

    // S1 output
    output logic        [MANTISSA_WIDTH:0]     s1_ext_mant_a_out,
    output logic        [MANTISSA_WIDTH:0]     s1_ext_mant_b_out,
    output logic        [MANTISSA_WIDTH:0]     s1_ext_mant_c_out,
    output logic        [EXPONENT_WIDTH - 1:0] s1_exp_a_out,
    output logic        [EXPONENT_WIDTH - 1:0] s1_exp_b_out,
    output logic        [EXPONENT_WIDTH - 1:0] s1_exp_c_out,
    output logic        [LZC_WIDTH - 1:0]      s1_lzc_a_out,
    output logic        [LZC_WIDTH - 1:0]      s1_lzc_b_out,
    output logic        [LZC_WIDTH - 1:0]      s1_lzc_c_out,
    output preproc_s1_flags_s                  s1_flags_out,

    // S2 input
    input  logic        [MANTISSA_WIDTH:0]     s2_ext_mant_a_in,
    input  logic        [MANTISSA_WIDTH:0]     s2_ext_mant_b_in,
    input  logic        [MANTISSA_WIDTH:0]     s2_ext_mant_c_in,
    input  logic        [EXPONENT_WIDTH - 1:0] s2_exp_a_in,
    input  logic        [EXPONENT_WIDTH - 1:0] s2_exp_b_in,
    input  logic        [EXPONENT_WIDTH - 1:0] s2_exp_c_in,
    input  logic        [LZC_WIDTH - 1:0]      s2_lzc_a_in,
    input  logic        [LZC_WIDTH - 1:0]      s2_lzc_b_in,
    input  logic        [LZC_WIDTH - 1:0]      s2_lzc_c_in,
    input  preproc_s1_flags_s                  s2_flags_in,

    // Pre-normalized operands and exponents for MALU
    output logic        [MANTISSA_WIDTH:0]     mant_a_out,
    output logic        [MANTISSA_WIDTH:0]     mant_b_out,
    output logic        [MANTISSA_WIDTH:0]     mant_c_out,
    output logic signed [REXP_SUM_WIDTH - 1:0] prod_exp_out,
    output logic signed [REXP_WIDTH - 1:0]     c_exp_or_pass_out,
    output preproc_flags_s                     flags_out
);

hsf3_preproc_s1 #(
    .EXPONENT_WIDTH(EXPONENT_WIDTH),
    .MANTISSA_WIDTH(MANTISSA_WIDTH),
    .FP_ROUND_MODE (FP_ROUND_MODE ),
    .EN_DAZ_MODE   (EN_DAZ_MODE   )
)
preproc_s1_inst
(
    .op_a_in       (op_a_in          ),
    .op_b_in       (op_b_in          ),
    .op_c_in       (op_c_in          ),
    .ext_mant_a_out(s1_ext_mant_a_out),
    .ext_mant_b_out(s1_ext_mant_b_out),
    .ext_mant_c_out(s1_ext_mant_c_out),
    .exp_a_out     (s1_exp_a_out     ),
    .exp_b_out     (s1_exp_b_out     ),
    .exp_c_out     (s1_exp_c_out     ),
    .lzc_a_out     (s1_lzc_a_out     ),
    .lzc_b_out     (s1_lzc_b_out     ),
    .lzc_c_out     (s1_lzc_c_out     ),
    .flags_out     (s1_flags_out     )
);

hsf3_preproc_s2 #(
    .EXPONENT_WIDTH(EXPONENT_WIDTH),
    .MANTISSA_WIDTH(MANTISSA_WIDTH),
    .EN_DAZ_MODE   (EN_DAZ_MODE   )
)
preproc_s2_inst
(
    .ext_mant_a_in    (s2_ext_mant_a_in ),
    .ext_mant_b_in    (s2_ext_mant_b_in ),
    .ext_mant_c_in    (s2_ext_mant_c_in ),
    .exp_a_in         (s2_exp_a_in      ),
    .exp_b_in         (s2_exp_b_in      ),
    .exp_c_in         (s2_exp_c_in      ),
    .lzc_a_in         (s2_lzc_a_in      ),
    .lzc_b_in         (s2_lzc_b_in      ),
    .lzc_c_in         (s2_lzc_c_in      ),
    .flags_in         (s2_flags_in      ),
    .mant_a_out       (mant_a_out       ),
    .mant_b_out       (mant_b_out       ),
    .mant_c_out       (mant_c_out       ),
    .prod_exp_out     (prod_exp_out     ),
    .c_exp_or_pass_out(c_exp_or_pass_out),
    .flags_out        (flags_out        )
);

endmodule : hsf3_preproc
