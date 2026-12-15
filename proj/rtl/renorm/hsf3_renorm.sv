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
// FILE NAME: hsf3_renorm.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 1.0
// VERSION DESCRIPTION: Introduce multi-stage Renorm architecture
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2026/11/23    First Edition
// 0.2        O. Tsusaki    2026/11/24    Enable coarse-fine refine shifter
//                                        to optimize area and performance
// 0.3        O. Tsusaki    2026/12/09    Fixed some lint problems
// 0.4        O. Tsusaki    2026/12/12    Area-optimization
//                                        - Replace the exception flags
//                                          determination by simple flags combination
//                                          to reduce the area
//                                        - Use lead valid flag (from coarse shifter)
//                                          to determine exact zero flag
// 0.5        O. Tsusaki    2026/12/13    Add support to FTZ mode
// 1.0        O. Tsusaki    2026/12/15    Introduce multi-stage Renorm architecture.
//                                        We divided the Renorm into 2 stages, S1 and S2.
//                                        S1 performs leading-one detection, exponent limit
//                                         evaluation, and coarse window control selection
//                                         (group index, fine offset, and empty flag).
//                                        S2 extracts the coarse window and sticky bit via
//                                         a 2-level bank mux, computes the normalized
//                                         exponent, and handles bypass output selection.
//                                        Internal signals are exported as S1 and S2 interfaces:
//                                        - For better performance, user can insert
//                                          a pipeline slice between S1 and S2 interfaces.
//                                        - For lower DFF usage or shorter latency,
//                                          user can connect S1 and S2 interfaces
//                                          name-by-name directly.
//-------------------------------------------------------------------------
// PURPOSE: Result renormalization unit (stage) for pipelined FMA
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME  RANGE           DESCRIPTION             DEFAULT VALUE
// EXPONENT_WIDTH  1-32            Exponent bit width      8
// MANTISSA_WIDTH  1-128           Mantissa bit width      23
// EN_FTZ_MODE     BOOL_FALSE/     Enable FTZ mode         BOOL_FALSE
//                 BOOL_TRUE
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Result renormalization unit (stage) for pipelined FMA
module hsf3_renorm
import hsf3_typedef_pkg::*;
import hs_ifr_misc_typedefs_pkg::*;
#(
    parameter int             EXPONENT_WIDTH = 8,
    parameter int             MANTISSA_WIDTH = 23,
    parameter bool_e          EN_FTZ_MODE    = BOOL_FALSE,
    `LP_MODULE int LZC_WIDTH           = $clog2(MANTISSA_WIDTH + 1 + 1),
    `LP_MODULE int REXP_WIDTH          = hs_math_basic_pkg::max(EXPONENT_WIDTH, LZC_WIDTH) + 1,
    `LP_MODULE int REXP_SUM_WIDTH      = REXP_WIDTH + 2,
    `LP_MODULE int FULL_PROD_WIDTH     = MANTISSA_WIDTH * 2 + 2,
    `LP_MODULE int PROD_GUARD_PAD      = (MANTISSA_WIDTH == 1) ? 1 : 0,   // Only needed when M = 1
    `LP_MODULE int ADD_LOW_WIDTH       = FULL_PROD_WIDTH + PROD_GUARD_PAD,
    `LP_MODULE int ADD_HIGH_WIDTH      = MANTISSA_WIDTH + 3,
    `LP_MODULE int ALIGNED_WIDTH       = ADD_LOW_WIDTH + ADD_HIGH_WIDTH,
    `LP_MODULE int SUM_WIDTH           = ALIGNED_WIDTH + 1,
    `LP_MODULE int EXT_MANT_WIDTH      = MANTISSA_WIDTH + 1,
    `LP_MODULE int WINDOW_WIDTH        = EXT_MANT_WIDTH + RENORM_WIN_EXT_BITS,
    `LP_MODULE int GROUP_SIZE          = 1 << RENORM_FINE_OFF_W,
    `LP_MODULE int PAD_LOW             = MANTISSA_WIDTH + 2,
    `LP_MODULE int VALID_WINDOW_COUNT  = (EN_FTZ_MODE == BOOL_TRUE) ? SUM_WIDTH : (SUM_WIDTH + PAD_LOW),
    `LP_MODULE int GROUP_COUNT         = (VALID_WINDOW_COUNT + GROUP_SIZE - 1) / GROUP_SIZE,
    // The bank size is a power of two so the group index can be split into two fields.
    `LP_MODULE int CANDIDATE_PER_BANK  = 4,
    `LP_MODULE int CANDIDATE_IDX_WIDTH = $clog2(CANDIDATE_PER_BANK),
    `LP_MODULE int GROUP_IDX_WIDTH     = (GROUP_COUNT > CANDIDATE_PER_BANK) ? $clog2(GROUP_COUNT) : CANDIDATE_IDX_WIDTH,
    `LP_MODULE int LEAD_IDX_WIDTH      = $clog2(SUM_WIDTH + 1) + 1
)
(
    // Input from AALU
    input  logic                    [SUM_WIDTH - 1:0]          mant_sum_in,
    input  logic             signed [REXP_SUM_WIDTH - 1:0]     exp_base_in,
    input  aalu_flags_s                                        flags_in,

    // S1 output
    output logic        [SUM_WIDTH - 1:0]                      s1_mant_sum_out,
    output logic signed [REXP_SUM_WIDTH - 1:0]                 s1_exp_base_out,
    output logic        [GROUP_IDX_WIDTH - 1:0]                s1_group_sel_out,
    output renorm_fine_off_t                                   s1_fine_offset_out,
    output logic signed [LEAD_IDX_WIDTH - 1:0]                 s1_lead_hi_out,
    output renorm_s1_flags_s                                   s1_flags_out,

    // S2 input
    input  logic        [SUM_WIDTH - 1:0]                      s2_mant_sum_in,
    input  logic signed [REXP_SUM_WIDTH - 1:0]                 s2_exp_base_in,
    input  logic        [GROUP_IDX_WIDTH - 1:0]                s2_group_sel_in,
    input  renorm_fine_off_t                                   s2_fine_offset_in,
    input  logic signed [LEAD_IDX_WIDTH - 1:0]                 s2_lead_hi_in,
    input  renorm_s1_flags_s                                   s2_flags_in,

    // Output to Round/Pack
    output logic                    [WINDOW_WIDTH - 1:0]       coarse_window_out,
    output renorm_fine_off_t                                   fine_offset_out,
    output logic                                               coarse_sticky_out,
    output logic             signed [REXP_SUM_WIDTH - 1:0]     exp_rnd_out,
    output renorm_flags_s                                      flags_out
);

hsf3_renorm_s1 #(
    .EXPONENT_WIDTH(EXPONENT_WIDTH),
    .MANTISSA_WIDTH(MANTISSA_WIDTH),
    .EN_FTZ_MODE   (EN_FTZ_MODE   )
)
renorm_s1_inst
(
    .mant_sum_in    (mant_sum_in       ),
    .exp_base_in    (exp_base_in       ),
    .flags_in       (flags_in          ),
    .mant_sum_out   (s1_mant_sum_out   ),
    .exp_base_out   (s1_exp_base_out   ),
    .group_sel_out  (s1_group_sel_out  ),
    .fine_offset_out(s1_fine_offset_out),
    .lead_hi_out    (s1_lead_hi_out    ),
    .flags_out      (s1_flags_out      )
);

hsf3_renorm_s2 #(
    .EXPONENT_WIDTH(EXPONENT_WIDTH),
    .MANTISSA_WIDTH(MANTISSA_WIDTH),
    .EN_FTZ_MODE   (EN_FTZ_MODE   )
)
renorm_s2_inst
(
    .mant_sum_in      (s2_mant_sum_in   ),
    .exp_base_in      (s2_exp_base_in   ),
    .group_sel_in     (s2_group_sel_in  ),
    .fine_offset_in   (s2_fine_offset_in),
    .lead_hi_in       (s2_lead_hi_in    ),
    .flags_in         (s2_flags_in      ),
    .coarse_window_out(coarse_window_out),
    .fine_offset_out  (fine_offset_out  ),
    .coarse_sticky_out(coarse_sticky_out),
    .exp_rnd_out      (exp_rnd_out      ),
    .flags_out        (flags_out        )
);

endmodule : hsf3_renorm
