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
// FILE NAME: hsf3_aalu_s2.sv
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
// PURPOSE: Part II of adder arithmetic logic unit (AALU) for pipelined FMA.
//          Upper-part inc/dec and full mantissa sum assembly.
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

// Part (stage) II of adder arithmetic logic unit (AALU) for pipelined FMA
module hsf3_aalu_s2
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
    `LP_MODULE int SUM_LOW_WIDTH  = ADD_LOW_WIDTH + 1,
    `LP_MODULE int SUM_WIDTH      = hsf3_sum_width(MUL_MANTISSA_WIDTH, ACC_MANTISSA_WIDTH)
)
(
    // Input from AALU S1
    input  logic                  [SUM_LOW_WIDTH - 1:0]     mant_sum_low_in,
    input  logic                  [ADD_HIGH_WIDTH - 1:0]    c_eff_high_in,
    input  logic           signed [REXP_SUM_WIDTH - 1:0]    exp_base_in,
    input  aalu_s1_flags_s                                  flags_in,

    // Output to Renorm
    output logic                  [SUM_WIDTH - 1:0]         mant_sum_out,
    output logic           signed [REXP_SUM_WIDTH - 1:0]    exp_base_out,
    output aalu_flags_s                                     flags_out
);

typedef logic [ADD_HIGH_WIDTH - 1:0] mant_high_t;

mant_high_t c_eff_high_carry_pos;
mant_high_t c_eff_high_carry_neg;
mant_high_t mant_sum_high;

assign c_eff_high_carry_pos = c_eff_high_in + ADD_HIGH_WIDTH'(1);
assign c_eff_high_carry_neg = c_eff_high_in - ADD_HIGH_WIDTH'(1);

always_comb begin : mant_high_sel
    if (!flags_in.add_sub) begin
        mant_sum_high = flags_in.c_has_carry_low ? c_eff_high_carry_pos : c_eff_high_in;
    end
    else if (flags_in.mant_is_neg) begin
        mant_sum_high = flags_in.c_has_carry_low ? c_eff_high_carry_neg : c_eff_high_in;
    end
    else begin
        mant_sum_high = '0;
    end
end : mant_high_sel

// Assemble final mantissa summary and forward exponent base
assign mant_sum_out         = {mant_sum_high, mant_sum_low_in};
always_comb begin : pass_exp_base
    exp_base_out = exp_base_in;
end : pass_exp_base

// Pass flags
always_comb begin : pass_flags
    flags_out.result_pass = flags_in.result_pass;
    flags_out.result_sign = flags_in.result_sign;
    flags_out.pass_inf    = flags_in.pass_inf;
    flags_out.pass_nan    = flags_in.pass_nan;
end : pass_flags

endmodule : hsf3_aalu_s2
