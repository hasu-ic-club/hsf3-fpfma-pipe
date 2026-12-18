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
// FILE NAME: hsf3_exp_sum.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.3
// VERSION DESCRIPTION: Support dual MUL/ACC exponent bias conversion
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2025/12/2     First Edition cloned from HSF2 v0.2
// 0.2        O. Tsusaki    2026/12/15    Add EXTRA_OFFSET parameter to fold
//                                        downstream constant exponent offset
//                                        into the bias subtraction
// 0.3        O. Tsusaki    2026/12/18    Support separate MUL/ACC exponent
//                                        widths and explicit EXP_SUM_WIDTH for
//                                        mixed-precision bias conversion
//-------------------------------------------------------------------------
// PURPOSE: Exponent summary (signed real exponent) for FMA
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE   DESCRIPTION                        DEFAULT VALUE
// MUL_EXPONENT_WIDTH  1-32    Multiplier exponent bit width      8
// ACC_EXPONENT_WIDTH  1-32    Accumulator exponent bit width     8
// REXP_MUL_WIDTH      2-33    Signed multiplier real exp width   9
// EXP_SUM_WIDTH       4-35    Signed output product exp width    11
// EXTRA_OFFSET        int     Extra signed offset added to       0
//                             product exponent (folded into
//                             bias subtraction)
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Exponent summary (signed real exponent) for FMA
module hsf3_exp_sum
#(
    parameter int MUL_EXPONENT_WIDTH = 8,
    parameter int ACC_EXPONENT_WIDTH = 8,
    parameter int REXP_MUL_WIDTH     = 9,
    parameter int EXP_SUM_WIDTH      = 11,
    parameter int EXTRA_OFFSET       = 0
)
(
    input  logic signed [REXP_MUL_WIDTH - 1:0] rexp_a_in,
    input  logic signed [REXP_MUL_WIDTH - 1:0] rexp_b_in,

    output logic signed [EXP_SUM_WIDTH - 1:0]  prod_exp
);

typedef logic signed [REXP_MUL_WIDTH:0]    mul_sum_t;
typedef logic signed [EXP_SUM_WIDTH - 1:0] sexp_t;

// Convert product exponent from MUL bias space to ACC bias space with folded anchor offset:
//   prod_exp = (rexp_a - MUL_BIAS) + (rexp_b - MUL_BIAS) + ACC_BIAS + EXTRA_OFFSET
//            = (rexp_a + rexp_b) - (2 * MUL_BIAS - ACC_BIAS - EXTRA_OFFSET)
localparam sexp_t MUL_BIAS     = (sexp_t'(1) << (MUL_EXPONENT_WIDTH - 1)) - sexp_t'(1);
localparam sexp_t ACC_BIAS     = (sexp_t'(1) << (ACC_EXPONENT_WIDTH - 1)) - sexp_t'(1);
localparam sexp_t CONST_OFFSET = (MUL_BIAS <<< 1) - ACC_BIAS - sexp_t'(EXTRA_OFFSET);

mul_sum_t rexp_ab_sum;

assign rexp_ab_sum = mul_sum_t'(rexp_a_in) + mul_sum_t'(rexp_b_in);
assign prod_exp    = sexp_t'(rexp_ab_sum) - CONST_OFFSET;

endmodule : hsf3_exp_sum
