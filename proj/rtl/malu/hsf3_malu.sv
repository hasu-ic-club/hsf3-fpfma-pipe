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
// FILE NAME: hsf3_malu.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 2.1
// VERSION DESCRIPTION: Support mixed MUL/ACC precision
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2026/11/23    First Edition
// 0.2        O. Tsusaki    2026/11/24    Optimized pipeline adjusted this
//                                        stage to second stage
// 1.0        O. Tsusaki    2026/12/13    New optimized pipeline for PPA
//                                        - Move operand C's pre-align to
//                                          this stage.
//                                        - Split shifted C into HIGH and LOW
//                                          bits, which only LOW bits needed
//                                          to be multiplexed with bypass mantissa,
//                                          and be added with product.
// 2.0        O. Tsusaki    2026/12/14    Introduce multi-stage MALU architecture.
//                                        We divided the MALU into 2 stages, S1 and S2.
//                                        Sideband logics (operand C pre-shift,
//                                         exponent base, etc) was divided into
//                                         two logic stage, and internal signals
//                                         exported as S1 and S2 interface.
//                                        - For better performance, user can insert
//                                          a pipeline slice between S1 and S2 interface.
//                                        - For lower DFF usage, or short latency,
//                                          user can connect S1 and S2 interface
//                                          name-by-name directly.
// 2.1        O. Tsusaki    2026/12/18    Support separate MUL/ACC precision widths
//-------------------------------------------------------------------------
// PURPOSE: Multiplier arithmetic logic unit (stage) for pipelined FMA
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE   DESCRIPTION                 DEFAULT VALUE
// MUL_EXPONENT_WIDTH  1-32    Multiplier exponent width   8
// MUL_MANTISSA_WIDTH  1-128   Multiplier mantissa width   23
// ACC_EXPONENT_WIDTH  1-32    Accumulator exponent width  8
// ACC_MANTISSA_WIDTH  1-128   Accumulator mantissa width  23
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hsf3_macros.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Multiplier arithmetic logic unit (stage) for pipelined FMA
module hsf3_malu
import hsf3_typedef_pkg::*;
#(
    parameter int             MUL_EXPONENT_WIDTH = 8,
    parameter int             MUL_MANTISSA_WIDTH = 23,
    parameter int             ACC_EXPONENT_WIDTH = 8,
    parameter int             ACC_MANTISSA_WIDTH = 23,
    `LP_MODULE int REXP_ACC_WIDTH  = hsf3_rexp_width(ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int REXP_SUM_WIDTH  = hsf3_rexp_sum_width(
            MUL_EXPONENT_WIDTH, MUL_MANTISSA_WIDTH, ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int FULL_PROD_WIDTH = hsf3_full_prod_width(MUL_MANTISSA_WIDTH),
    `LP_MODULE int ALIGNED_WIDTH   = hsf3_aligned_width(MUL_MANTISSA_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int C_SHIFT_WIDTH   = ALIGNED_WIDTH + 1,
    `LP_MODULE int SFT_AMT_WIDTH   = $clog2(C_SHIFT_WIDTH + 1)
)
(
    // Input from previous stage
    input  logic                  [MUL_MANTISSA_WIDTH:0]    mant_a_in,
    input  logic                  [MUL_MANTISSA_WIDTH:0]    mant_b_in,
    input  logic                  [ACC_MANTISSA_WIDTH:0]    mant_c_in,
    input  logic           signed [REXP_SUM_WIDTH - 1:0]    prod_exp_in,
    input  logic           signed [REXP_ACC_WIDTH - 1:0]    c_exp_or_pass_in,
    input  preproc_flags_s                                  flags_in,

    // S1 output
    output logic                  [MUL_MANTISSA_WIDTH:0]    s1_mant_a_out,
    output logic                  [MUL_MANTISSA_WIDTH:0]    s1_mant_b_out,
    output logic                  [ACC_MANTISSA_WIDTH:0]    s1_mant_c_out,
    output logic                  [SFT_AMT_WIDTH - 1:0]     s1_c_sft_amt_out,
    output logic           signed [REXP_SUM_WIDTH - 1:0]    s1_exp_base_out,
    output malu_s1_flags_s                                  s1_flags_out,

    // S2 input
    input  logic                  [MUL_MANTISSA_WIDTH:0]    s2_mant_a_in,
    input  logic                  [MUL_MANTISSA_WIDTH:0]    s2_mant_b_in,
    input  logic                  [ACC_MANTISSA_WIDTH:0]    s2_mant_c_in,
    input  logic                  [SFT_AMT_WIDTH - 1:0]     s2_c_sft_amt_in,
    input  logic           signed [REXP_SUM_WIDTH - 1:0]    s2_exp_base_in,
    input  malu_s1_flags_s                                  s2_flags_in,

    // Output to AALU
    output logic                  [FULL_PROD_WIDTH - 1:0]   prod_mant_out,
    output logic                  [ALIGNED_WIDTH - 1:0]     c_aligned_out,
    output logic           signed [REXP_SUM_WIDTH - 1:0]    exp_base_out,
    output malu_flags_s                                     flags_out
);

// Mantissa of A and B always pass through S1
always_comb begin : pass_a_b_mant
    s1_mant_a_out = mant_a_in;
    s1_mant_b_out = mant_b_in;
end : pass_a_b_mant

// Core multiplier for A and B's mantissa
hsf3_cmul #(
    .DATA_WIDTH(MUL_MANTISSA_WIDTH + 1)
)
cmul_inst
(
    .op_a_in   (s2_mant_a_in ),
    .op_b_in   (s2_mant_b_in ),
    .result_out(prod_mant_out)
);

// Sideband logic S1
hsf3_malu_s1 #(
    .MUL_EXPONENT_WIDTH(MUL_EXPONENT_WIDTH),
    .MUL_MANTISSA_WIDTH(MUL_MANTISSA_WIDTH),
    .ACC_EXPONENT_WIDTH(ACC_EXPONENT_WIDTH),
    .ACC_MANTISSA_WIDTH(ACC_MANTISSA_WIDTH)
)
malu_s1_inst
(
    .mant_c_in       (mant_c_in       ),
    .prod_exp_in     (prod_exp_in     ),
    .c_exp_or_pass_in(c_exp_or_pass_in),
    .flags_in        (flags_in        ),
    .mant_c_out      (s1_mant_c_out   ),
    .c_sft_amt_out   (s1_c_sft_amt_out),
    .exp_base_out    (s1_exp_base_out ),
    .flags_out       (s1_flags_out    )
);

// Sideband logic S2
hsf3_malu_s2 #(
    .MUL_EXPONENT_WIDTH(MUL_EXPONENT_WIDTH),
    .MUL_MANTISSA_WIDTH(MUL_MANTISSA_WIDTH),
    .ACC_EXPONENT_WIDTH(ACC_EXPONENT_WIDTH),
    .ACC_MANTISSA_WIDTH(ACC_MANTISSA_WIDTH)
)
malu_s2_inst
(
    .mant_c_in    (s2_mant_c_in   ),
    .c_sft_amt_in (s2_c_sft_amt_in),
    .exp_base_in  (s2_exp_base_in ),
    .flags_in     (s2_flags_in    ),
    .c_aligned_out(c_aligned_out  ),
    .exp_base_out (exp_base_out   ),
    .flags_out    (flags_out      )
);

endmodule : hsf3_malu
