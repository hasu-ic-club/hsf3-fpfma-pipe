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
// RELEASE VERSION: 0.3
// VERSION DESCRIPTION: Area optimization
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
    `LP_MODULE int EXT_MANT_WIDTH   = MANTISSA_WIDTH + 1,
    `LP_MODULE int FULL_PROD_WIDTH  = MANTISSA_WIDTH * 2 + 2,
    `LP_MODULE int ALIGNED_WIDTH    = FULL_PROD_WIDTH + 2,
    `LP_MODULE int SUM_WIDTH        = ALIGNED_WIDTH + 1,
    `LP_MODULE int SFT_AMOUNT_WIDTH = $clog2(ALIGNED_WIDTH + 1)
)
(
    // Raw product, C mantissa and alignment control
    input  logic                  [FULL_PROD_WIDTH - 1:0]   prod_mant_in,
    input  logic                  [EXT_MANT_WIDTH - 1:0]    c_mant_in,
    input  logic           signed [REXP_SUM_WIDTH - 1:0]    exp_base_in,
    input  logic                  [SFT_AMOUNT_WIDTH - 1:0]  sft_amount_in,
    input  logic                                            shift_prod_in,
    input  logic                                            cmp_mant_en_in,
    input  malu_flags_s                                     flags_in,

    // Adder result output
    output logic                  [SUM_WIDTH - 1:0]         mant_sum_out,
    output logic           signed [REXP_SUM_WIDTH - 1:0]    exp_base_out,

    output aalu_flags_s                                     flags_out
);

`HSF3_MANTISSA_ALIGNED_TYPEDEF(MANTISSA_WIDTH);

typedef logic [SUM_WIDTH - 1:0] mant_sum_t;
typedef logic [EXT_MANT_WIDTH + 1 - 1:0] prod_mant_t;

// Product alignment
mant_aligned_t prod_mant;
mant_aligned_t c_mant;
mant_aligned_t mant_unshifted;
mant_aligned_t mant_to_shift;
mant_aligned_t mant_shifted;

// Alignment result to adder
prod_mant_t    prod_mant_cmp;
logic          c_large;
logic          unshifted_is_larger;
logic          invert_unshifted;
logic          invert_shifted;

// Adder result
mant_sum_t     mant_sum;

// Right-shift the operand with the smaller base exponent.
assign prod_mant             = {prod_mant_in, 2'b00};
assign c_mant                = {1'b0, c_mant_in, {(MANTISSA_WIDTH + 2){1'b0}}};
assign mant_unshifted        = shift_prod_in ? c_mant : prod_mant;
assign mant_to_shift         = shift_prod_in ? prod_mant : c_mant;

hsf3_jam_rshift #(
    .DATA_WIDTH       (ALIGNED_WIDTH   ),
    .SFT_AMOUNT_WIDTH (SFT_AMOUNT_WIDTH),
    .RADIX_EXP2       (2               ),
    .JAM_GRP_SIZE_EXP2(2               )
)
align_rshift_inst (
    .data_in (mant_to_shift),
    .sft_in  (sft_amount_in),
    .data_out(mant_shifted )
);

// For exponent differences of 0 and -1, C is unshifted.
// Compare fixed product slices in parallel with the right shifter.
// The unshifted product can have two integer bits.
assign prod_mant_cmp         = shift_prod_in ?
    {1'b0, prod_mant_in[FULL_PROD_WIDTH - 1:MANTISSA_WIDTH + 1]} :
    prod_mant_in[FULL_PROD_WIDTH - 1:MANTISSA_WIDTH];
assign c_large               = cmp_mant_en_in ?
    (prod_mant_cmp < {1'b0, c_mant_in}) : shift_prod_in;

// For subtraction, negate the smaller magnitude at its existing adder input.
assign unshifted_is_larger   = (c_large == shift_prod_in);
assign invert_unshifted      = flags_in.add_sub && !unshifted_is_larger;
assign invert_shifted        = flags_in.add_sub && unshifted_is_larger;

// Core adder
hsf3_cadder #(
    .DATA_WIDTH(ALIGNED_WIDTH)
)
cadder_inst
(
    .op_a_in   (mant_unshifted  ),
    .op_b_in   (mant_shifted    ),
    .invert_a  (invert_unshifted),
    .invert_b  (invert_shifted  ),
    .result_out(mant_sum        )
);

// Forward the encoded bypass mantissa and exponent.
// Fix on v0.3, use mux on lower bits of mant_sum_out.
always_comb begin : bypass_fwd
    // MSB slice, forward directly because the bypass result
    // only use LSBs (<MANTISSA_WIDTH)
    mant_sum_out[SUM_WIDTH - 1 : MANTISSA_WIDTH] =
        mant_sum[SUM_WIDTH - 1 : MANTISSA_WIDTH];

    // LSB slice
    mant_sum_out[MANTISSA_WIDTH - 1:0]           = flags_in.result_pass ?
        c_mant_in[MANTISSA_WIDTH - 1:0] : mant_sum[MANTISSA_WIDTH - 1:0];

    exp_base_out                                 = exp_base_in;
end : bypass_fwd

// Pass other flags
assign flags_out.result_pass = flags_in.result_pass;
assign flags_out.result_sign = (flags_in.result_pass || c_large) ? flags_in.c_sign : flags_in.prod_sign;
assign flags_out.pass_inf    = flags_in.pass_inf;
assign flags_out.pass_nan    = flags_in.pass_nan;

endmodule : hsf3_aalu
