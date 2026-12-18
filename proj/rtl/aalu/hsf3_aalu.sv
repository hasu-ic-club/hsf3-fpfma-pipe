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
// RELEASE VERSION: 2.1
// VERSION DESCRIPTION: Support mixed MUL/ACC precision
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
// 1.0        O. Tsusaki    2026/12/13    New optimized pipeline for PPA
//                                        - Move-out the align shifter for both
//                                          operand C and product. New architecture
//                                          only needs C to align, and it's already
//                                          aligned in stage II (MALU).
// 2.0        O. Tsusaki    2026/12/15    Split AALU into S1 (lower dual add/sub
//                                        and sign/bypass) and S2 (upper inc/dec
//                                        and sum assembly) with optional intra-stage
//                                        slice ports.
// 2.1        O. Tsusaki    2026/12/18    Support separate MUL/ACC precision widths
//-------------------------------------------------------------------------
// PURPOSE: Adder arithmetic logic unit (stage) for pipelined FMA
//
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

// Adder arithmetic logic unit (stage) for pipelined FMA
module hsf3_aalu
import hsf3_typedef_pkg::*;
#(
    parameter int             MUL_EXPONENT_WIDTH = 8,
    parameter int             MUL_MANTISSA_WIDTH = 23,
    parameter int             ACC_EXPONENT_WIDTH = 8,
    parameter int             ACC_MANTISSA_WIDTH = 23,
    `LP_MODULE int REXP_SUM_WIDTH  = hsf3_rexp_sum_width(
            MUL_EXPONENT_WIDTH, MUL_MANTISSA_WIDTH, ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int FULL_PROD_WIDTH = hsf3_full_prod_width(MUL_MANTISSA_WIDTH),
    `LP_MODULE int ADD_LOW_WIDTH   = hsf3_add_low_width(MUL_MANTISSA_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int ADD_HIGH_WIDTH  = hsf3_add_high_width(ACC_MANTISSA_WIDTH),
    `LP_MODULE int ALIGNED_WIDTH   = hsf3_aligned_width(MUL_MANTISSA_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int SUM_LOW_WIDTH   = ADD_LOW_WIDTH + 1,
    `LP_MODULE int SUM_WIDTH       = hsf3_sum_width(MUL_MANTISSA_WIDTH, ACC_MANTISSA_WIDTH)
)
(
    // Input from MALU
    input  logic                  [FULL_PROD_WIDTH - 1:0]   prod_mant_in,
    input  logic                  [ALIGNED_WIDTH - 1:0]     c_aligned_in,
    input  logic           signed [REXP_SUM_WIDTH - 1:0]    exp_base_in,
    input  malu_flags_s                                     flags_in,

    // S1 output
    output logic                  [SUM_LOW_WIDTH - 1:0]     s1_mant_sum_low_out,
    output logic                  [ADD_HIGH_WIDTH - 1:0]    s1_c_eff_high_out,
    output logic           signed [REXP_SUM_WIDTH - 1:0]    s1_exp_base_out,
    output aalu_s1_flags_s                                  s1_flags_out,

    // S2 input
    input  logic                  [SUM_LOW_WIDTH - 1:0]     s2_mant_sum_low_in,
    input  logic                  [ADD_HIGH_WIDTH - 1:0]    s2_c_eff_high_in,
    input  logic           signed [REXP_SUM_WIDTH - 1:0]    s2_exp_base_in,
    input  aalu_s1_flags_s                                  s2_flags_in,

    // Output to Renorm
    output logic                  [SUM_WIDTH - 1:0]         mant_sum_out,
    output logic           signed [REXP_SUM_WIDTH - 1:0]    exp_base_out,
    output aalu_flags_s                                     flags_out
);

hsf3_aalu_s1 #(
    .MUL_EXPONENT_WIDTH(MUL_EXPONENT_WIDTH),
    .MUL_MANTISSA_WIDTH(MUL_MANTISSA_WIDTH),
    .ACC_EXPONENT_WIDTH(ACC_EXPONENT_WIDTH),
    .ACC_MANTISSA_WIDTH(ACC_MANTISSA_WIDTH)
)
aalu_s1_inst
(
    .prod_mant_in    (prod_mant_in       ),
    .c_aligned_in    (c_aligned_in       ),
    .exp_base_in     (exp_base_in        ),
    .flags_in        (flags_in           ),
    .mant_sum_low_out(s1_mant_sum_low_out),
    .c_eff_high_out  (s1_c_eff_high_out  ),
    .exp_base_out    (s1_exp_base_out    ),
    .flags_out       (s1_flags_out       )
);

hsf3_aalu_s2 #(
    .MUL_EXPONENT_WIDTH(MUL_EXPONENT_WIDTH),
    .MUL_MANTISSA_WIDTH(MUL_MANTISSA_WIDTH),
    .ACC_EXPONENT_WIDTH(ACC_EXPONENT_WIDTH),
    .ACC_MANTISSA_WIDTH(ACC_MANTISSA_WIDTH)
)
aalu_s2_inst
(
    .mant_sum_low_in(s2_mant_sum_low_in),
    .c_eff_high_in  (s2_c_eff_high_in  ),
    .exp_base_in    (s2_exp_base_in    ),
    .flags_in       (s2_flags_in       ),
    .mant_sum_out   (mant_sum_out      ),
    .exp_base_out   (exp_base_out      ),
    .flags_out      (flags_out         )
);

endmodule : hsf3_aalu
