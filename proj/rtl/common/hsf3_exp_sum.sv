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
// RELEASE VERSION: 0.2
// VERSION DESCRIPTION: Add EXTRA_OFFSET parameter for constant offset folding
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2025/12/2     First Edition cloned from HSF2 v0.2
// 0.2        O. Tsusaki    2026/12/15    Add EXTRA_OFFSET parameter to fold
//                                        downstream constant exponent offset
//                                        into the bias subtraction
//-------------------------------------------------------------------------
// PURPOSE: Exponent summary (signed real exponent) for FMA
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME  RANGE           DESCRIPTION                        DEFAULT VALUE
// EXPONENT_WIDTH  1-32            Exponent bit width                 8
// REXP_WIDTH      1-33            Signed real exponent width         9
// EXTRA_OFFSET    int             Extra signed offset added to       0
//                                 product exponent (folded into
//                                 bias subtraction)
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
    parameter  int EXPONENT_WIDTH = 8,
    parameter  int REXP_WIDTH     = 9,
    parameter  int EXTRA_OFFSET   = 0,
    `LP_MODULE int EXP_SUM_WIDTH  = REXP_WIDTH + 2
)
(
    input  logic signed [REXP_WIDTH - 1:0]    rexp_a_in,
    input  logic signed [REXP_WIDTH - 1:0]    rexp_b_in,

    output logic signed [EXP_SUM_WIDTH - 1:0] prod_exp
);

typedef logic signed [EXP_SUM_WIDTH - 1:0] sexp_t;

sexp_t offset;      // Constant offset

sexp_t rexp_a;
sexp_t rexp_b;
sexp_t prod_exp_int;

// Extend the signed exponent
assign offset       = sexp_t'((1 << (EXPONENT_WIDTH - 1)) - 1) - sexp_t'(EXTRA_OFFSET);
assign rexp_a       = sexp_t'(rexp_a_in);
assign rexp_b       = sexp_t'(rexp_b_in);

// Product exponent = expA + expB - (bias - EXTRA_OFFSET)
assign prod_exp_int = rexp_a + rexp_b - offset;
assign prod_exp     = prod_exp_int;

endmodule : hsf3_exp_sum
