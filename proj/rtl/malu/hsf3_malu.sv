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
// RELEASE VERSION: 1.0
// VERSION DESCRIPTION: New optimized pipeline for PPA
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
//-------------------------------------------------------------------------
// PURPOSE: Multiplier arithmetic logic unit (stage) for pipelined FMA
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME  RANGE           DESCRIPTION             DEFAULT VALUE
// EXPONENT_WIDTH  1-32            Exponent bit width      8
// MANTISSA_WIDTH  1-128           Mantissa bit width      23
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
    parameter int             EXPONENT_WIDTH = 8,
    parameter int             MANTISSA_WIDTH = 23,
    `LP_MODULE int LZC_WIDTH        = $clog2(MANTISSA_WIDTH + 1 + 1),
    `LP_MODULE int REXP_WIDTH       = hs_math_basic_pkg::max(EXPONENT_WIDTH, LZC_WIDTH) + 1,
    `LP_MODULE int REXP_SUM_WIDTH   = REXP_WIDTH + 2,
    `LP_MODULE int FULL_PROD_WIDTH  = MANTISSA_WIDTH * 2 + 2,
    `LP_MODULE int PROD_GUARD_PAD   = (MANTISSA_WIDTH == 1) ? 1 : 0,   // Only needed when M = 1
    `LP_MODULE int ADD_LOW_WIDTH    = FULL_PROD_WIDTH + PROD_GUARD_PAD,
    `LP_MODULE int ADD_HIGH_WIDTH   = MANTISSA_WIDTH + 3,
    `LP_MODULE int ALIGNED_WIDTH    = ADD_LOW_WIDTH + ADD_HIGH_WIDTH
)
(
    // Pre-normalized operands and exponents
    input  logic                  [MANTISSA_WIDTH:0]        mant_a_in,
    input  logic                  [MANTISSA_WIDTH:0]        mant_b_in,
    input  logic                  [MANTISSA_WIDTH:0]        c_mant_in,
    input  logic           signed [REXP_SUM_WIDTH - 1:0]    prod_exp_in,
    input  logic           signed [REXP_WIDTH - 1:0]        c_exp_or_pass_in,
    input  preproc_flags_s                                  flags_in,

    // Raw product and C mantissa for AALU
    output logic                  [FULL_PROD_WIDTH - 1:0]   prod_mant_out,
    output logic                  [ALIGNED_WIDTH - 1:0]     c_aligned_out,
    output logic           signed [REXP_SUM_WIDTH - 1:0]    exp_base_out,
    output malu_flags_s                                     flags_out
);

// Pre-shift operand C for align and add
localparam int C_SHIFT_WIDTH    = ALIGNED_WIDTH + 1;
localparam int C_ANCHOR_EXP_OFF = MANTISSA_WIDTH + 4;
localparam int SFT_AMT_WIDTH    = $clog2(C_SHIFT_WIDTH + 1);
localparam int EXP_CALC_WIDTH   = REXP_SUM_WIDTH + 1;

typedef logic signed [REXP_SUM_WIDTH - 1:0] rexp_sum_t;
typedef logic signed [EXP_CALC_WIDTH - 1:0] exp_calc_t;
typedef logic [SFT_AMT_WIDTH - 1:0] sft_amt_t;
typedef logic [C_SHIFT_WIDTH - 1:0] c_sft_data_t;

exp_calc_t     prod_anchor_exp;
exp_calc_t     sft_amt_raw;
sft_amt_t      c_sft_amt;
logic          c_very_large;                                // Compare with product result

c_sft_data_t   c_shifted;

// Core multiplier for A and B's mantissa
hsf3_cmul #(
    .DATA_WIDTH(MANTISSA_WIDTH + 1)
)
cmul_inst
(
    .op_a_in   (mant_a_in    ),
    .op_b_in   (mant_b_in    ),
    .result_out(prod_mant_out)
);

// Calculate the pre-shift amount of C operand
assign prod_anchor_exp        = exp_calc_t'(prod_exp_in) + exp_calc_t'(C_ANCHOR_EXP_OFF);
assign sft_amt_raw            = prod_anchor_exp - exp_calc_t'(c_exp_or_pass_in);

//  If C shifter amount < 0, it means C is too large than
//  the product result, and full product can be seen as a sticky
assign c_very_large           = !flags_in.c_zero && (sft_amt_raw < exp_calc_t'(0));

always_comb begin : c_sft_amt_dete
    if (flags_in.result_pass || flags_in.c_zero || c_very_large) begin
        c_sft_amt = '0;
    end
    else if (sft_amt_raw >= exp_calc_t'(C_SHIFT_WIDTH)) begin
        c_sft_amt = sft_amt_t'(C_SHIFT_WIDTH);
    end
    else begin
        c_sft_amt = sft_amt_raw[SFT_AMT_WIDTH - 1:0];
    end
end : c_sft_amt_dete

hsf3_narrow_jam_rshift #(
    .IN_DATA_WIDTH    (MANTISSA_WIDTH + 1),
    .OUT_DATA_WIDTH   (C_SHIFT_WIDTH     ),
    .SFT_AMOUNT_WIDTH (SFT_AMT_WIDTH     ),
    .RADIX_EXP2       (2                 ),
    .JAM_GRP_SIZE_EXP2(2                 )
)
c_align_rsft_inst
(
    .data_in (c_mant_in),
    .sft_in  (c_sft_amt),
    .data_out(c_shifted)
);

assign flags_out.c_sft_sticky = c_shifted[0];

always_comb begin : c_aligned_out_bypass
    // Higher bits are passed directly
    c_aligned_out[ADD_LOW_WIDTH +: ADD_HIGH_WIDTH]  =
        c_shifted[1 + ADD_LOW_WIDTH +: ADD_HIGH_WIDTH];
    c_aligned_out[ADD_LOW_WIDTH - 1:MANTISSA_WIDTH] =
        c_shifted[1 + MANTISSA_WIDTH +: (ADD_LOW_WIDTH - MANTISSA_WIDTH)];

    // Lower bits need to selected from shifted result or
    // bypass C mantissa
    c_aligned_out[MANTISSA_WIDTH - 1:0]             = flags_in.result_pass ?
        c_mant_in[MANTISSA_WIDTH - 1:0] :
        c_shifted[1 +: MANTISSA_WIDTH];
end : c_aligned_out_bypass

// Exponent base determine
always_comb begin : exp_base_sel
    if (flags_in.result_pass) begin
        exp_base_out = rexp_sum_t'(c_exp_or_pass_in);
    end
    else if (c_very_large) begin
        exp_base_out = rexp_sum_t'(c_exp_or_pass_in);
    end
    else begin
        exp_base_out = prod_exp_in + rexp_sum_t'(C_ANCHOR_EXP_OFF);
    end
end : exp_base_sel

// Determine addition or substraction
assign flags_out.add_sub      = !flags_in.result_pass && !flags_in.c_zero &&
    (flags_in.prod_sign ^ flags_in.c_sign);

// Pass the flags
always_comb begin : pass_flags
    flags_out.prod_sign   = flags_in.prod_sign;
    flags_out.c_sign      = flags_in.c_sign;
    flags_out.result_pass = flags_in.result_pass;
    flags_out.pass_inf    = flags_in.pass_inf;
    flags_out.pass_nan    = flags_in.pass_nan;
end : pass_flags

endmodule : hsf3_malu
