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
// FILE NAME: hsf3_rnd_pack.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 1.0
// VERSION DESCRIPTION: Introduce multi-stage Rnd/Pack architecture
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2026/11/24    First Edition
// 0.2        O. Tsusaki    2026/11/24    Add fine renormalization module to this stage.
//                                        This module receives the coarse shift amounts
//                                        from renorm stage and calculate the final result.
// 0.3        O. Tsusaki    2026/12/13    Add support to FTZ mode
// 1.0        O. Tsusaki    2026/12/15    Introduce multi-stage Rnd/Pack architecture.
//                                        We divided Rnd/Pack into 2 stages, S1 and S2.
//                                        S1 performs fine renormalization shifting on the
//                                         coarse window to extract the pre-round mantissa
//                                         and GRS bits.
//                                        S2 performs GRS rounding, post-round renorm,
//                                         overflow/underflow handling, final packing, and
//                                         exception flag classification.
//                                        Internal signals are exported as S1 and S2 interfaces:
//                                        - For better performance, user can insert
//                                          a pipeline slice between S1 and S2 interfaces.
//                                        - For lower DFF usage or shorter latency,
//                                          user can connect S1 and S2 interfaces
//                                          name-by-name directly.
//-------------------------------------------------------------------------
// PURPOSE: Rounding and repack unit (stage) for pipelined FMA
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME  RANGE           DESCRIPTION             DEFAULT VALUE
// EXPONENT_WIDTH  1-32            Exponent bit width      8
// MANTISSA_WIDTH  1-128           Mantissa bit width      23
// FP_ROUND_MODE   fp_round_mode_e Floating point rounding FP_ROUND_MODE_TIES_TO_EVEN
//                                 mode
// EN_FTZ_MODE     BOOL_FALSE/     Enable FTZ mode         BOOL_FALSE
//                 BOOL_TRUE
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hsf3_macros.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Rounding and repack unit (stage) for pipelined FMA
module hsf3_rnd_pack
import hsf3_typedef_pkg::*;
import hs_ifr_misc_typedefs_pkg::*;
#(
    parameter int             EXPONENT_WIDTH = 8,
    parameter int             MANTISSA_WIDTH = 23,
    parameter bool_e          EN_FTZ_MODE    = BOOL_FALSE,
    parameter fp_round_mode_e FP_ROUND_MODE  = FP_ROUND_MODE_TIES_TO_EVEN,
    `LP_MODULE int OP_WIDTH       = 1 + EXPONENT_WIDTH + MANTISSA_WIDTH,
    `LP_MODULE int LZC_WIDTH      = $clog2(MANTISSA_WIDTH + 1 + 1),
    `LP_MODULE int REXP_WIDTH     = hs_math_basic_pkg::max(EXPONENT_WIDTH, LZC_WIDTH) + 1,
    `LP_MODULE int REXP_SUM_WIDTH = REXP_WIDTH + 2,
    `LP_MODULE int EXT_MANT_WIDTH = MANTISSA_WIDTH + 1,
    `LP_MODULE int WINDOW_WIDTH   = EXT_MANT_WIDTH + RENORM_WIN_EXT_BITS
)
(
    // Input renormalization result
    input  logic        [WINDOW_WIDTH - 1:0]   coarse_window_in,
    input  renorm_fine_off_t                   fine_offset_in,
    input  logic                               coarse_sticky_in,
    input  logic signed [REXP_SUM_WIDTH - 1:0] exp_rnd_in,
    input  renorm_flags_s                      flags_in,

    // S1 output
    output logic        [EXT_MANT_WIDTH - 1:0] s1_mant_pre_rnd_out,
    output grs_s                               s1_grs_out,
    output logic signed [REXP_SUM_WIDTH - 1:0] s1_exp_rnd_out,
    output renorm_flags_s                      s1_flags_out,

    // S2 input
    input  logic        [EXT_MANT_WIDTH - 1:0] s2_mant_pre_rnd_in,
    input  grs_s                               s2_grs_in,
    input  logic signed [REXP_SUM_WIDTH - 1:0] s2_exp_rnd_in,
    input  renorm_flags_s                      s2_flags_in,

    // Final packed result and exceptions
    output logic        [OP_WIDTH - 1:0]       result_out,
    output exception_flags_s                   exception_out
);

hsf3_rndpack_s1 #(
    .EXPONENT_WIDTH(EXPONENT_WIDTH),
    .MANTISSA_WIDTH(MANTISSA_WIDTH)
)
rndpack_s1_inst
(
    .coarse_window_in(coarse_window_in   ),
    .fine_offset_in  (fine_offset_in     ),
    .coarse_sticky_in(coarse_sticky_in   ),
    .exp_rnd_in      (exp_rnd_in         ),
    .flags_in        (flags_in           ),
    .mant_pre_rnd_out(s1_mant_pre_rnd_out),
    .grs_out         (s1_grs_out         ),
    .exp_rnd_out     (s1_exp_rnd_out     ),
    .flags_out       (s1_flags_out       )
);

hsf3_rndpack_s2 #(
    .EXPONENT_WIDTH(EXPONENT_WIDTH),
    .MANTISSA_WIDTH(MANTISSA_WIDTH),
    .EN_FTZ_MODE   (EN_FTZ_MODE   ),
    .FP_ROUND_MODE (FP_ROUND_MODE )
)
rndpack_s2_inst
(
    .mant_pre_rnd_in(s2_mant_pre_rnd_in),
    .grs_in         (s2_grs_in         ),
    .exp_rnd_in     (s2_exp_rnd_in     ),
    .flags_in       (s2_flags_in       ),
    .result_out     (result_out        ),
    .exception_out  (exception_out     )
);

endmodule : hsf3_rnd_pack
