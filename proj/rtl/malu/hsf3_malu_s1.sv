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
// FILE NAME: hsf3_malu_s1.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.2
// VERSION DESCRIPTION: Support mixed MUL/ACC precision
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2026/12/14    First Edition
// 0.2        O. Tsusaki    2026/12/18    Support separate MUL/ACC precision widths
//-------------------------------------------------------------------------
// PURPOSE: Part (stage) I of multiplier arithmetic logic unit (MALU)
//          for pipelined FMA
//          Actually, this module doesn't included a multiplier, it including
//          sideband logics like C-operand pre-process and align.
//          The core multiplier is in a independent module, but on the same
//          pipeline stage of this module.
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

// Part (stage) I of multiplier arithmetic logic unit (MALU) for pipelined FMA
module hsf3_malu_s1
import hsf3_typedef_pkg::*;
#(
    parameter int             MUL_EXPONENT_WIDTH = 8,
    parameter int             MUL_MANTISSA_WIDTH = 23,
    parameter int             ACC_EXPONENT_WIDTH = 8,
    parameter int             ACC_MANTISSA_WIDTH = 23,
    `LP_MODULE int REXP_ACC_WIDTH = hsf3_rexp_width(ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int REXP_SUM_WIDTH = hsf3_rexp_sum_width(
            MUL_EXPONENT_WIDTH, MUL_MANTISSA_WIDTH, ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int ALIGNED_WIDTH  = hsf3_aligned_width(MUL_MANTISSA_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int C_SHIFT_WIDTH  = ALIGNED_WIDTH + 1,
    `LP_MODULE int SFT_AMT_WIDTH  = $clog2(C_SHIFT_WIDTH + 1)
)
(
    input  logic                  [ACC_MANTISSA_WIDTH:0]    mant_c_in,
    input  logic           signed [REXP_SUM_WIDTH - 1:0]    prod_exp_in,
    input  logic           signed [REXP_ACC_WIDTH - 1:0]    c_exp_or_pass_in,
    input  preproc_flags_s                                  flags_in,

    output logic                  [ACC_MANTISSA_WIDTH:0]    mant_c_out,
    output logic                  [SFT_AMT_WIDTH - 1:0]     c_sft_amt_out,
    output logic           signed [REXP_SUM_WIDTH - 1:0]    exp_base_out,
    output malu_s1_flags_s                                  flags_out
);

localparam int EXP_CALC_WIDTH   = REXP_SUM_WIDTH + 1;

typedef logic signed [REXP_SUM_WIDTH - 1:0] rexp_sum_t;
typedef logic signed [EXP_CALC_WIDTH - 1:0] exp_calc_t;
typedef logic [SFT_AMT_WIDTH - 1:0] sft_amt_t;

exp_calc_t     prod_anchor_exp;
exp_calc_t     sft_amt_raw;
logic          c_very_large;                         // Compare with product result

// Calculate the pre-shift amount of C operand
assign prod_anchor_exp        = exp_calc_t'(prod_exp_in);
assign sft_amt_raw            = prod_anchor_exp - exp_calc_t'(c_exp_or_pass_in);

//  If C shifter amount < 0, it means C is too large than
//  the product result, and full product can be seen as a sticky
assign c_very_large           = !flags_in.c_zero && (sft_amt_raw < exp_calc_t'(0));

always_comb begin : c_sft_amt_dete
    if (flags_in.result_pass || flags_in.c_zero || c_very_large) begin
        c_sft_amt_out = '0;
    end
    else if (sft_amt_raw >= exp_calc_t'(C_SHIFT_WIDTH)) begin
        c_sft_amt_out = sft_amt_t'(C_SHIFT_WIDTH);
    end
    else begin
        c_sft_amt_out = sft_amt_raw[SFT_AMT_WIDTH - 1:0];
    end
end : c_sft_amt_dete

// Exponent base determine
always_comb begin : exp_base_sel
    if (flags_in.result_pass) begin
        exp_base_out = rexp_sum_t'(c_exp_or_pass_in);
    end
    else if (c_very_large) begin
        exp_base_out = rexp_sum_t'(c_exp_or_pass_in);
    end
    else begin
        exp_base_out = prod_exp_in;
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

// Pass the C mantissa
always_comb begin : pass_mant_c
    mant_c_out = mant_c_in;
end : pass_mant_c

endmodule : hsf3_malu_s1
