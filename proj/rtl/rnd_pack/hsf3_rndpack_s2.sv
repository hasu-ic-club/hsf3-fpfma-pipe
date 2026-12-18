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
// FILE NAME: hsf3_rndpack_s2.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.2
// VERSION DESCRIPTION: Support mixed MUL/ACC precision
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2026/12/15    First Edition
// 0.2        O. Tsusaki    2026/12/18    Support separate MUL/ACC precision widths
//-------------------------------------------------------------------------
// PURPOSE: Part II of rounding and repack unit (Rnd/Pack) for pipelined FMA.
//          GRS rounding, post-round renorm, packing, and exception flags.
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE           DESCRIPTION                 DEFAULT VALUE
// MUL_EXPONENT_WIDTH  1-32            Multiplier exponent width   8
// MUL_MANTISSA_WIDTH  1-128           Multiplier mantissa width   23
// ACC_EXPONENT_WIDTH  1-32            Accumulator exponent width  8
// ACC_MANTISSA_WIDTH  1-128           Accumulator mantissa width  23
// FP_ROUND_MODE       fp_round_mode_e Floating point rounding     FP_ROUND_MODE_TIES_TO_EVEN
//                                     mode
// EN_FTZ_MODE         BOOL_FALSE/     Enable FTZ mode             BOOL_FALSE
//                     BOOL_TRUE
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hsf3_macros.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Part (stage) II of rounding and repack unit (Rnd/Pack) for pipelined FMA
module hsf3_rndpack_s2
import hsf3_typedef_pkg::*;
import hs_ifr_misc_typedefs_pkg::*;
#(
    parameter int             MUL_EXPONENT_WIDTH = 8,
    parameter int             MUL_MANTISSA_WIDTH = 23,
    parameter int             ACC_EXPONENT_WIDTH = 8,
    parameter int             ACC_MANTISSA_WIDTH = 23,
    parameter bool_e          EN_FTZ_MODE        = BOOL_FALSE,
    parameter fp_round_mode_e FP_ROUND_MODE      = FP_ROUND_MODE_TIES_TO_EVEN,
    `LP_MODULE int OP_WIDTH       = hsf3_op_width(ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int REXP_SUM_WIDTH = hsf3_rexp_sum_width(
            MUL_EXPONENT_WIDTH, MUL_MANTISSA_WIDTH, ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int EXT_MANT_WIDTH = ACC_MANTISSA_WIDTH + 1
)
(
    // Input from Rnd/Pack S1
    input  logic        [EXT_MANT_WIDTH - 1:0] mant_pre_rnd_in,
    input  grs_s                               grs_in,
    input  logic signed [REXP_SUM_WIDTH - 1:0] exp_rnd_in,
    input  renorm_flags_s                      flags_in,

    // Final packed result and exceptions
    output logic        [OP_WIDTH - 1:0]       result_out,
    output exception_flags_s                   exception_out
);

`HSF3_MANTISSA_TYPEDEF(ACC_MANTISSA_WIDTH);
`HSF3_EXPONENT_TYPEDEF(ACC_EXPONENT_WIDTH);
`HSF3_EXT_MANT_TYPEDEF(ACC_MANTISSA_WIDTH);
`HSF3_FP_TYPEDEF(ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH);

typedef logic signed [REXP_SUM_WIDTH - 1:0] srexp_t;

localparam fp_exp_t INF_EXPONENT        = '1;
localparam fp_exp_t MAX_FINITE_EXPONENT = INF_EXPONENT - fp_exp_t'(1);

// GRS rounding output
fp_ext_mant_t       rnd_mant;
logic               rnd_cout;

// Rounding and renormalization result
srexp_t             rnd_renorm_exp;
fp_ext_mant_t       rnd_renorm_mant;
logic               hidden_bit;
logic               finite_overflow;
logic               finite_underflow;                                 // Only for FTZ
logic               ovfl_to_inf;

// Output result
fp_s                fp_out;

// GRS rounding
hsf3_grs_round #(
    .MANTISSA_WIDTH(ACC_MANTISSA_WIDTH),
    .FP_ROUND_MODE (FP_ROUND_MODE     )
)
grs_round_inst
(
    .sign_in     (flags_in.result_sign),
    .ext_mant_in (mant_pre_rnd_in     ),
    .grs_in      (grs_in              ),
    .rnd_mant_out(rnd_mant            ),
    .rnd_cout    (rnd_cout            )
);

// Determine the rounded renormalization exponent and mantissa
always_comb begin : rnd_cout_sel
    if (rnd_cout) begin
        rnd_renorm_exp  = (exp_rnd_in + srexp_t'(1));
        rnd_renorm_mant = {rnd_cout, rnd_mant[1 +: ACC_MANTISSA_WIDTH]};
    end
    else begin
        rnd_renorm_exp  = exp_rnd_in;
        rnd_renorm_mant = rnd_mant;
    end
end : rnd_cout_sel

// Hidden bit
assign hidden_bit      = rnd_renorm_mant[ACC_MANTISSA_WIDTH];

// Compare the full exponent before truncating it for packing.
assign finite_overflow = hidden_bit &&
    (rnd_renorm_exp > srexp_t'({1'b0, MAX_FINITE_EXPONENT}));
assign ovfl_to_inf     = (FP_ROUND_MODE == FP_ROUND_MODE_TIES_TO_EVEN) ||
    ((FP_ROUND_MODE == FP_ROUND_MODE_TOWARD_POSITIVE) && !flags_in.result_sign) ||
    ((FP_ROUND_MODE == FP_ROUND_MODE_TOWARD_NEGATIVE) && flags_in.result_sign);

// FTZ mode: any non-zero result with exp_norm < 1 flushes to signed zero
`GENERATE_START
if (EN_FTZ_MODE == BOOL_FALSE) begin : g_prec_no_udfl
    assign finite_underflow = '0;
end : g_prec_no_udfl
else begin : g_ftz_udfl
    assign finite_underflow = (exp_rnd_in < srexp_t'(1));
end : g_ftz_udfl
`GENERATE_END

// Output selection
always_comb begin : out_mux
    if (flags_in.result_pass) begin
        fp_out.sign     = flags_in.result_sign;
        fp_out.exp      = exp_rnd_in[ACC_EXPONENT_WIDTH - 1:0];
        fp_out.mantissa = mant_pre_rnd_in[ACC_MANTISSA_WIDTH - 1:0];
    end
    else if (flags_in.exact_zero) begin
        fp_out.sign     = (FP_ROUND_MODE == FP_ROUND_MODE_TOWARD_NEGATIVE);
        fp_out.exp      = '0;
        fp_out.mantissa = '0;
    end
    else if (finite_underflow) begin    // Only for FTZ, flush to zero
        fp_out.sign     = flags_in.result_sign;
        fp_out.exp      = '0;
        fp_out.mantissa = '0;
    end
    else if (finite_overflow) begin
        fp_out.sign     = flags_in.result_sign;
        fp_out.exp      = ovfl_to_inf ? INF_EXPONENT : MAX_FINITE_EXPONENT;
        fp_out.mantissa = ovfl_to_inf ? '0 : '1;
    end
    else begin
        fp_out.sign     = flags_in.result_sign;
        fp_out.exp      = (EN_FTZ_MODE == BOOL_TRUE || hidden_bit) ?
            rnd_renorm_exp[ACC_EXPONENT_WIDTH - 1:0] : '0;
        fp_out.mantissa = rnd_renorm_mant[ACC_MANTISSA_WIDTH - 1:0];
    end
end : out_mux

assign result_out      = fp_out;

// Classify the selected result, including bypasses and overflow results.
always_comb begin : e_flag_out
    exception_out.is_nan = flags_in.result_pass && flags_in.pass_nan;
    exception_out.is_inf = (flags_in.result_pass && flags_in.pass_inf) ||
        (!flags_in.result_pass && !flags_in.exact_zero && !finite_underflow &&
            finite_overflow && ovfl_to_inf);
end : e_flag_out

endmodule : hsf3_rndpack_s2
