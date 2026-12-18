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
// FILE NAME: hsf3_aalu_s1.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.2
// VERSION DESCRIPTION: Support mixed MUL/ACC precision and zero-padded low adder optimization
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2026/12/15    First Edition
// 0.2        O. Tsusaki    2026/12/18    Support separate MUL/ACC precision widths
//                                        and split zero-padded low bits out of the
//                                        dual cadder when PROD_GUARD_PAD > 0
//-------------------------------------------------------------------------
// PURPOSE: Part I of adder arithmetic logic unit (AALU) for pipelined FMA.
//          Lower-part dual add/sub, negation sign check, and bypass mux.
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

// Part (stage) I of adder arithmetic logic unit (AALU) for pipelined FMA
module hsf3_aalu_s1
import hsf3_typedef_pkg::*;
#(
    parameter int             MUL_EXPONENT_WIDTH = 8,
    parameter int             MUL_MANTISSA_WIDTH = 23,
    parameter int             ACC_EXPONENT_WIDTH = 8,
    parameter int             ACC_MANTISSA_WIDTH = 23,
    `LP_MODULE int REXP_SUM_WIDTH  = hsf3_rexp_sum_width(
            MUL_EXPONENT_WIDTH, MUL_MANTISSA_WIDTH, ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int FULL_PROD_WIDTH = hsf3_full_prod_width(MUL_MANTISSA_WIDTH),
    `LP_MODULE int PROD_GUARD_PAD  = hsf3_prod_guard_pad(MUL_MANTISSA_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int ADD_LOW_WIDTH   = hsf3_add_low_width(MUL_MANTISSA_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int ADD_HIGH_WIDTH  = hsf3_add_high_width(ACC_MANTISSA_WIDTH),
    `LP_MODULE int ALIGNED_WIDTH   = hsf3_aligned_width(MUL_MANTISSA_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int SUM_LOW_WIDTH   = ADD_LOW_WIDTH + 1
)
(
    // Input from MALU
    input  logic                  [FULL_PROD_WIDTH - 1:0]   prod_mant_in,
    input  logic                  [ALIGNED_WIDTH - 1:0]     c_aligned_in,
    input  logic           signed [REXP_SUM_WIDTH - 1:0]    exp_base_in,
    input  malu_flags_s                                     flags_in,

    // Output to AALU S2
    output logic                  [SUM_LOW_WIDTH - 1:0]     mant_sum_low_out,
    output logic                  [ADD_HIGH_WIDTH - 1:0]    c_eff_high_out,
    output logic           signed [REXP_SUM_WIDTH - 1:0]    exp_base_out,
    output aalu_s1_flags_s                                  flags_out
);

typedef logic [ADD_LOW_WIDTH - 1:0]  mant_add_low_t;
typedef logic [ADD_HIGH_WIDTH - 1:0] mant_high_t;
typedef logic [SUM_LOW_WIDTH - 1:0]  mant_sum_low_t;

// LSB mantissas to add each other
mant_add_low_t c_eff_low;
logic          c_has_carry_low;

// High slice and sign/magnitude control
mant_high_t    c_eff_high;
logic          c_high_non_zero;
logic          mant_is_neg;

mant_add_low_t mant_sum_low;
mant_sum_low_t mant_sum_low_raw;

// Split aligned C into lower (aligned with product) and upper slices
assign c_eff_low             = c_aligned_in[ADD_LOW_WIDTH - 1:0];
assign c_eff_high            = c_aligned_in[ADD_LOW_WIDTH +: ADD_HIGH_WIDTH];

// Lower mantissa negation determination
assign c_high_non_zero       = |c_eff_high;
assign mant_is_neg           = flags_in.add_sub && (c_high_non_zero || !c_has_carry_low);

// Core dual adders for lower mantissa bits.
// When PROD_GUARD_PAD > 0, the low padded product bits are 0: keep the dual adders
// at FULL_PROD_WIDTH and handle the low padded bits with an incrementer and zero-detect carry.
`GENERATE_START
if (PROD_GUARD_PAD > 0) begin : g_prod_guard_pad
    logic [PROD_GUARD_PAD - 1:0]  c_eff_low_lo;
    logic [FULL_PROD_WIDTH - 1:0] c_eff_low_hi;
    logic [FULL_PROD_WIDTH - 1:0] sum_non_carry_hi;
    logic [FULL_PROD_WIDTH - 1:0] sum_carry_hi;
    logic [PROD_GUARD_PAD - 1:0]  sum_carry_lo;
    logic                         low_carry_to_hi;

    assign c_eff_low_lo    = c_eff_low[PROD_GUARD_PAD - 1:0];
    assign c_eff_low_hi    = c_eff_low[PROD_GUARD_PAD +: FULL_PROD_WIDTH];

    hsf3_cadder #(
        .DATA_WIDTH(FULL_PROD_WIDTH)
    )
    cadder_non_carry_inst
    (
        .op_a_in   (c_eff_low_hi    ),
        .op_b_in   (prod_mant_in    ),
        .invert_a  (flags_in.add_sub),
        .carry_in  (1'b0            ),
        .result_out(sum_non_carry_hi),
        .carry_out (c_has_carry_low )
    );

    hsf3_cadder #(
        .DATA_WIDTH(FULL_PROD_WIDTH)
    )
    cadder_carry_inst
    (
        .op_a_in   (c_eff_low_hi    ),
        .op_b_in   (prod_mant_in    ),
        .invert_a  (flags_in.add_sub),
        .carry_in  (1'b1            ),
        .result_out(sum_carry_hi    ),
        .carry_out (                )
    );

    assign low_carry_to_hi = ~|c_eff_low_lo;
    assign sum_carry_lo    = (~c_eff_low_lo) + PROD_GUARD_PAD'(1);

    always_comb begin : mant_low_sel
        if (mant_is_neg) begin
            mant_sum_low = {~sum_non_carry_hi, c_eff_low_lo};
        end
        else if (flags_in.add_sub && !flags_in.c_sft_sticky) begin
            mant_sum_low = {low_carry_to_hi ? sum_carry_hi : sum_non_carry_hi, sum_carry_lo};
        end
        else begin
            mant_sum_low = {sum_non_carry_hi, flags_in.add_sub ? ~c_eff_low_lo : c_eff_low_lo};
        end
    end : mant_low_sel
end : g_prod_guard_pad
else begin : g_prod_no_pad
    mant_add_low_t sum_non_carry_low;
    mant_add_low_t sum_carry_low;

    hsf3_cadder #(
        .DATA_WIDTH(ADD_LOW_WIDTH)
    )
    cadder_non_carry_inst
    (
        .op_a_in   (c_eff_low        ),
        .op_b_in   (prod_mant_in     ),
        .invert_a  (flags_in.add_sub ),
        .carry_in  (1'b0             ),
        .result_out(sum_non_carry_low),
        .carry_out (c_has_carry_low  )
    );

    // The synthesizer should share some logic between these
    // two adders
    hsf3_cadder #(
        .DATA_WIDTH(ADD_LOW_WIDTH)
    )
    cadder_carry_inst
    (
        .op_a_in   (c_eff_low       ),
        .op_b_in   (prod_mant_in    ),
        .invert_a  (flags_in.add_sub),
        .carry_in  (1'b1            ),
        .result_out(sum_carry_low   ),
        .carry_out (                )
    );

    always_comb begin : mant_low_sel
        if (mant_is_neg) begin
            mant_sum_low = ~sum_non_carry_low;
        end
        else if (flags_in.add_sub && !flags_in.c_sft_sticky) begin
            mant_sum_low = sum_carry_low;
        end
        else begin
            mant_sum_low = sum_non_carry_low;
        end
    end : mant_low_sel
end : g_prod_no_pad
`GENERATE_END

assign mant_sum_low_raw      = {mant_sum_low, flags_in.c_sft_sticky};

// Bypass mantissa mux (contained within the lower slice)
always_comb begin : bypass_fwd_low
    mant_sum_low_out[SUM_LOW_WIDTH - 1 : ACC_MANTISSA_WIDTH] =
        mant_sum_low_raw[SUM_LOW_WIDTH - 1 : ACC_MANTISSA_WIDTH];

    mant_sum_low_out[ACC_MANTISSA_WIDTH - 1:0]               = flags_in.result_pass ?
        c_aligned_in[ACC_MANTISSA_WIDTH - 1:0] : mant_sum_low_raw[ACC_MANTISSA_WIDTH - 1:0];
end : bypass_fwd_low

// Pass high slice of C and exponent base
always_comb begin : pass_high_and_exp
    c_eff_high_out = c_eff_high;
    exp_base_out   = exp_base_in;
end : pass_high_and_exp

// Pass flags and S2 control
always_comb begin : pass_flags
    flags_out.result_pass     = flags_in.result_pass;
    flags_out.result_sign     = (flags_in.result_pass || mant_is_neg) ? flags_in.c_sign : flags_in.prod_sign;
    flags_out.pass_inf        = flags_in.pass_inf;
    flags_out.pass_nan        = flags_in.pass_nan;
    flags_out.add_sub         = flags_in.add_sub;
    flags_out.c_has_carry_low = c_has_carry_low;
    flags_out.mant_is_neg     = mant_is_neg;
end : pass_flags

endmodule : hsf3_aalu_s1
