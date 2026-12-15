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
// FILE NAME: hsf3_rndpack_s1.sv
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
// PURPOSE: Part (stage) I of rounding and repack unit (Rnd/Pack)
//          for pipelined FMA.
//          This module performs fine renormalization shifting on the
//          coarse window to extract the pre-round mantissa and GRS bits,
//          and forwards the rounding exponent and flags to S2.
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

// Part (stage) I of rounding and repack unit (Rnd/Pack) for pipelined FMA
module hsf3_rndpack_s1
import hsf3_typedef_pkg::*;
#(
    parameter int EXPONENT_WIDTH = 8,
    parameter int MANTISSA_WIDTH = 23,
    `LP_MODULE int LZC_WIDTH      = $clog2(MANTISSA_WIDTH + 1 + 1),
    `LP_MODULE int REXP_WIDTH     = hs_math_basic_pkg::max(EXPONENT_WIDTH, LZC_WIDTH) + 1,
    `LP_MODULE int REXP_SUM_WIDTH = REXP_WIDTH + 2,
    `LP_MODULE int EXT_MANT_WIDTH = MANTISSA_WIDTH + 1,
    `LP_MODULE int WINDOW_WIDTH   = EXT_MANT_WIDTH + RENORM_WIN_EXT_BITS
)
(
    // Input from Renorm
    input  logic        [WINDOW_WIDTH - 1:0]   coarse_window_in,
    input  renorm_fine_off_t                   fine_offset_in,
    input  logic                               coarse_sticky_in,
    input  logic signed [REXP_SUM_WIDTH - 1:0] exp_rnd_in,
    input  renorm_flags_s                      flags_in,

    // Output to Rnd/Pack S2
    output logic        [EXT_MANT_WIDTH - 1:0] mant_pre_rnd_out,
    output grs_s                               grs_out,
    output logic signed [REXP_SUM_WIDTH - 1:0] exp_rnd_out,
    output renorm_flags_s                      flags_out
);

hsf3_renorm_fine #(
    .MANTISSA_WIDTH(MANTISSA_WIDTH)
)
renorm_fine_inst
(
    .coarse_window_in(coarse_window_in),
    .fine_offset_in  (fine_offset_in  ),
    .coarse_sticky_in(coarse_sticky_in),
    .mant_pre_rnd_out(mant_pre_rnd_out),
    .grs_out         (grs_out         )
);

// Pass rounding exponent and flags to S2
always_comb begin : pass_exp_flags
    exp_rnd_out = exp_rnd_in;
    flags_out   = flags_in;
end : pass_exp_flags

endmodule : hsf3_rndpack_s1
