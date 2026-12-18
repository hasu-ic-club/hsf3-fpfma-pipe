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
// FILE NAME: hsf3_malu_s2.sv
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
// PURPOSE: Part (stage) II of multiplier arithmetic logic unit (MALU)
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

// Part (stage) II of multiplier arithmetic logic unit (MALU) for pipelined FMA
module hsf3_malu_s2
import hsf3_typedef_pkg::*;
#(
    parameter int             MUL_EXPONENT_WIDTH = 8,
    parameter int             MUL_MANTISSA_WIDTH = 23,
    parameter int             ACC_EXPONENT_WIDTH = 8,
    parameter int             ACC_MANTISSA_WIDTH = 23,
    `LP_MODULE int REXP_SUM_WIDTH = hsf3_rexp_sum_width(
            MUL_EXPONENT_WIDTH, MUL_MANTISSA_WIDTH, ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int ADD_LOW_WIDTH  = hsf3_add_low_width(MUL_MANTISSA_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int ADD_HIGH_WIDTH = hsf3_add_high_width(ACC_MANTISSA_WIDTH),
    `LP_MODULE int ALIGNED_WIDTH  = hsf3_aligned_width(MUL_MANTISSA_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int C_SHIFT_WIDTH  = ALIGNED_WIDTH + 1,
    `LP_MODULE int SFT_AMT_WIDTH  = $clog2(C_SHIFT_WIDTH + 1)
)
(
    input  logic                  [ACC_MANTISSA_WIDTH:0]  mant_c_in,
    input  logic                  [SFT_AMT_WIDTH - 1:0]   c_sft_amt_in,
    input  logic           signed [REXP_SUM_WIDTH - 1:0]  exp_base_in,
    input  malu_s1_flags_s                                flags_in,

    output logic                  [ALIGNED_WIDTH - 1:0]   c_aligned_out,
    output logic           signed [REXP_SUM_WIDTH - 1:0]  exp_base_out,
    output malu_flags_s                                   flags_out
);

typedef logic [C_SHIFT_WIDTH - 1:0] c_sft_data_t;

c_sft_data_t c_shifted;

// C mantissa pre-shifter
hsf3_narrow_jam_rshift #(
    .IN_DATA_WIDTH    (ACC_MANTISSA_WIDTH + 1),
    .OUT_DATA_WIDTH   (C_SHIFT_WIDTH         ),
    .SFT_AMOUNT_WIDTH (SFT_AMT_WIDTH         ),
    .RADIX_EXP2       (2                     ),
    .JAM_GRP_SIZE_EXP2(2                     )
)
c_align_rsft_inst
(
    .data_in (mant_c_in   ),
    .sft_in  (c_sft_amt_in),
    .data_out(c_shifted   )
);

assign flags_out.c_sft_sticky = c_shifted[0];

always_comb begin : c_aligned_out_bypass
    // Higher bits are passed directly
    c_aligned_out[ADD_LOW_WIDTH +: ADD_HIGH_WIDTH]      =
        c_shifted[1 + ADD_LOW_WIDTH +: ADD_HIGH_WIDTH];
    c_aligned_out[ADD_LOW_WIDTH - 1:ACC_MANTISSA_WIDTH] =
        c_shifted[1 + ACC_MANTISSA_WIDTH +: (ADD_LOW_WIDTH - ACC_MANTISSA_WIDTH)];

    // Lower bits need to selected from shifted result or
    // bypass C mantissa (ADD_LOW_WIDTH >= ACC_MANTISSA_WIDTH + 4 > ACC_MANTISSA_WIDTH)
    c_aligned_out[ACC_MANTISSA_WIDTH - 1:0]             = flags_in.result_pass ?
        mant_c_in[ACC_MANTISSA_WIDTH - 1:0] :
        c_shifted[1 +: ACC_MANTISSA_WIDTH];
end : c_aligned_out_bypass

// Pass the exponent base
always_comb begin : pass_exp_base
    exp_base_out = exp_base_in;
end : pass_exp_base

// Pass the flags
always_comb begin : pass_flags
    flags_out.prod_sign   = flags_in.prod_sign;
    flags_out.c_sign      = flags_in.c_sign;
    flags_out.result_pass = flags_in.result_pass;
    flags_out.pass_inf    = flags_in.pass_inf;
    flags_out.pass_nan    = flags_in.pass_nan;
    flags_out.add_sub     = flags_in.add_sub;
end : pass_flags

endmodule : hsf3_malu_s2
