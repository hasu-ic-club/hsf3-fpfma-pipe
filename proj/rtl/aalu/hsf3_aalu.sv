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
// FILE NAME: hsf3_aalu.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 1.0
// VERSION DESCRIPTION: New optimized pipeline for PPA
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2026/11/23    First Edition
// 0.2        O. Tsusaki    2026/11/25    Use new exact zero determination
//                                        logic. Check only higher bits for
//                                        equality determination, and lower
//                                        bits only need to check all-zero.
//                                        This avoid the large comparator and
//                                        reduce the area.
// 0.3        O. Tsusaki    2026/12/12    Area optimization
//                                        - Refine the mux on mantissa summary
//                                          output for bypass. The bypass data
//                                          only use lower bits of full summary.
//                                          So we only need mux on lower bits.
//                                        - Remove exact zero determination.
//                                          Move this logic to renorm stage,
//                                          using coarse shifter's 'lead_nonzero'
//                                          flag to export it.
// 1.0         O. Tsusaki   2026/12/13    New optimized pipeline for PPA
//                                        - Move-out the align shifter for both
//                                          operand C and product. New architecture
//                                          only needs C to align, and it's already
//                                          aligned in stage II (MALU).
//-------------------------------------------------------------------------
// PURPOSE: Adder arithmetic logic unit (stage) for pipelined FMA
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

// Adder arithmetic logic unit (stage) for pipelined FMA
module hsf3_aalu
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
    `LP_MODULE int SUM_WIDTH        = ALIGNED_WIDTH + 1
)
(
    // Raw product, C mantissa and alignment control
    input  logic                  [FULL_PROD_WIDTH - 1:0]   prod_mant_in,
    input  logic                  [ALIGNED_WIDTH - 1:0]     c_aligned_in,
    input  logic           signed [REXP_SUM_WIDTH - 1:0]    exp_base_in,
    input  malu_flags_s                                     flags_in,

    // Adder result output
    output logic                  [SUM_WIDTH - 1:0]         mant_sum_out,
    output logic           signed [REXP_SUM_WIDTH - 1:0]    exp_base_out,

    output aalu_flags_s                                     flags_out
);

// LSB number for adder
typedef logic [ADD_LOW_WIDTH - 1:0]  mant_add_low_t;
typedef logic [ADD_HIGH_WIDTH - 1:0] mant_high_t;

typedef logic [SUM_WIDTH - 1:0] mant_sum_t;

// LSB mantissas to add each other
mant_add_low_t prod_low;
mant_add_low_t c_eff_low;
logic          c_has_carry_low;
mant_add_low_t sum_non_carry_low;
mant_add_low_t sum_carry_low;

// Mantissa result
mant_high_t    c_eff_high;
logic          c_high_non_zero;
logic          mant_is_neg;

mant_high_t    mant_sum_high;
mant_add_low_t mant_sum_low;
mant_sum_t     mant_sum;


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

// The synthesizer should shared some logic between these
// two adder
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

// Mantissa result generation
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

always_comb begin : mant_high_sel
    if (!flags_in.add_sub) begin
        mant_sum_high = c_has_carry_low ?
            (c_eff_high + ADD_HIGH_WIDTH'(1)) : c_eff_high;
    end
    else if (mant_is_neg) begin
        mant_sum_high = c_has_carry_low ?
            (c_eff_high - ADD_HIGH_WIDTH'(1)) : c_eff_high;
    end
    else begin
        mant_sum_high = '0;
    end
end : mant_high_sel

assign mant_sum              = {mant_sum_high, mant_sum_low, flags_in.c_sft_sticky};

// Forward the encoded bypass mantissa and exponent.
// Fix on v0.3, use mux on lower bits of mant_sum_out.
always_comb begin : bypass_fwd
    // MSB slice, forward directly because the bypass result
    // only use LSBs (<MANTISSA_WIDTH)
    mant_sum_out[SUM_WIDTH - 1 : MANTISSA_WIDTH] =
        mant_sum[SUM_WIDTH - 1 : MANTISSA_WIDTH];

    // LSB slice
    mant_sum_out[MANTISSA_WIDTH - 1:0]           = flags_in.result_pass ?
        c_aligned_in[MANTISSA_WIDTH - 1:0] : mant_sum[MANTISSA_WIDTH - 1:0];

    exp_base_out                                 = exp_base_in;
end : bypass_fwd

// Pass other flags
assign flags_out.result_pass = flags_in.result_pass;
assign flags_out.result_sign = (flags_in.result_pass || mant_is_neg) ? flags_in.c_sign : flags_in.prod_sign;
assign flags_out.pass_inf    = flags_in.pass_inf;
assign flags_out.pass_nan    = flags_in.pass_nan;

endmodule : hsf3_aalu
