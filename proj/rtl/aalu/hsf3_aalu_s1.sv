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
// RELEASE VERSION: 0.1
// VERSION DESCRIPTION: First edition
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2026/12/15    First Edition
//-------------------------------------------------------------------------
// PURPOSE: Part (stage) I of adder arithmetic logic unit (AALU)
//          for pipelined FMA.
//          This module computes the lower-part dual addition/subtraction,
//          negation sign determination, lower-part mantissa selection
//          (including bypass multiplexing), and forwards the upper C slice
//          and carry/sign control flags to S2.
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

// Part (stage) I of adder arithmetic logic unit (AALU) for pipelined FMA
module hsf3_aalu_s1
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
    `LP_MODULE int ALIGNED_WIDTH    = ADD_LOW_WIDTH + ADD_HIGH_WIDTH,
    `LP_MODULE int SUM_LOW_WIDTH    = ADD_LOW_WIDTH + 1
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
mant_add_low_t prod_low;
mant_add_low_t c_eff_low;
logic          c_has_carry_low;
mant_add_low_t sum_non_carry_low;
mant_add_low_t sum_carry_low;

// High slice and sign/magnitude control
mant_high_t    c_eff_high;
logic          c_high_non_zero;
logic          mant_is_neg;

mant_add_low_t mant_sum_low;
mant_sum_low_t mant_sum_low_raw;

// Add lower bits of mantissas (from product and aligned C)
`GENERATE_START
// Padding the product (when M = 1)
if (PROD_GUARD_PAD > 0) begin : g_prod_guard_pad
    assign prod_low = {prod_mant_in, {PROD_GUARD_PAD{1'b0}}};
end : g_prod_guard_pad
else begin : g_prod_no_pad
    assign prod_low = prod_mant_in;
end : g_prod_no_pad
`GENERATE_END

// Core adder
// We calculate the prod +/- c (lower bits) plus carry or not
// simultaneously to reduce the timing path
assign c_eff_low             = c_aligned_in[ADD_LOW_WIDTH - 1:0];
assign c_eff_high            = c_aligned_in[ADD_LOW_WIDTH +: ADD_HIGH_WIDTH];

hsf3_cadder #(
    .DATA_WIDTH(ADD_LOW_WIDTH)
)
cadder_non_carry_inst
(
    .op_a_in   (c_eff_low        ),
    .op_b_in   (prod_low         ),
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
    .op_b_in   (prod_low        ),
    .invert_a  (flags_in.add_sub),
    .carry_in  (1'b1            ),
    .result_out(sum_carry_low   ),
    .carry_out (                )
);

// Lower mantissa result and negation determination
assign c_high_non_zero       = |c_eff_high;
assign mant_is_neg           = flags_in.add_sub && (c_high_non_zero || !c_has_carry_low);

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

assign mant_sum_low_raw      = {mant_sum_low, flags_in.c_sft_sticky};

// Forward the encoded bypass mantissa on the lower bits.
// Since ADD_LOW_WIDTH + 1 > MANTISSA_WIDTH for all valid MANTISSA_WIDTH >= 1,
// bypass multiplexing is completely contained in the lower slice.
always_comb begin : bypass_fwd_low
    mant_sum_low_out[SUM_LOW_WIDTH - 1 : MANTISSA_WIDTH] =
        mant_sum_low_raw[SUM_LOW_WIDTH - 1 : MANTISSA_WIDTH];

    mant_sum_low_out[MANTISSA_WIDTH - 1:0]               = flags_in.result_pass ?
        c_aligned_in[MANTISSA_WIDTH - 1:0] : mant_sum_low_raw[MANTISSA_WIDTH - 1:0];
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
