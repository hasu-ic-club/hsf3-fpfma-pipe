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
// RELEASE VERSION: 0.5
// VERSION DESCRIPTION: Support FTZ mode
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
    `LP_MODULE int LZC_WIDTH       = $clog2(MANTISSA_WIDTH + 1 + 1),
    `LP_MODULE int REXP_WIDTH      = hs_math_basic_pkg::max(EXPONENT_WIDTH, LZC_WIDTH) + 1,
    `LP_MODULE int REXP_SUM_WIDTH  = REXP_WIDTH + 2,
    `LP_MODULE int FULL_PROD_WIDTH = MANTISSA_WIDTH * 2 + 2,
    `LP_MODULE int PROD_GUARD_PAD  = (MANTISSA_WIDTH == 1) ? 1 : 0,   // Only needed when M = 1
    `LP_MODULE int ADD_LOW_WIDTH   = FULL_PROD_WIDTH + PROD_GUARD_PAD,
    `LP_MODULE int ADD_HIGH_WIDTH  = MANTISSA_WIDTH + 3,
    `LP_MODULE int ALIGNED_WIDTH   = ADD_LOW_WIDTH + ADD_HIGH_WIDTH,
    `LP_MODULE int SUM_WIDTH       = ALIGNED_WIDTH + 1,
    `LP_MODULE int EXT_MANT_WIDTH  = MANTISSA_WIDTH + 1,
    `LP_MODULE int WINDOW_WIDTH    = EXT_MANT_WIDTH + RENORM_WINDOW_EXTRA_BITS
)
(
    // Input adder result
    input  logic                    [SUM_WIDTH - 1:0]          mant_sum_in,
    input  logic             signed [REXP_SUM_WIDTH - 1:0]     exp_base_in,

    input  aalu_flags_s                                        flags_in,

    // Renormalization result output
    output logic                    [WINDOW_WIDTH - 1:0]       coarse_window_out,
    output renorm_fine_off_t                                   fine_offset_out,
    output logic                                               coarse_sticky_out,
    output logic             signed [REXP_SUM_WIDTH - 1:0]     exp_rnd_out,

    output renorm_flags_s                                      flags_out
);

localparam int        SUM_MSB_IDX       = SUM_WIDTH - 1;
localparam int        LEAD_IDX_WIDTH    = $clog2(SUM_WIDTH + 1) + 1;
localparam int        RENORM_CALC_WIDTH = REXP_SUM_WIDTH + 1;

typedef logic signed [REXP_SUM_WIDTH - 1:0] prod_rexp_t;
typedef logic signed [LEAD_IDX_WIDTH - 1:0] lead_idx_t;
typedef logic        [WINDOW_WIDTH - 1:0]      renorm_window_t;
typedef logic signed [RENORM_CALC_WIDTH - 1:0] renorm_calc_t;

// Exponent limit
renorm_calc_t         exp_base_calc;
renorm_calc_t         limit_hi;                                     // Lower-bound bit index of coarse window


// Pre-round exponent
lead_idx_t            lead_hi;                                      // Most 1 bit index of mantissa summary
renorm_calc_t         exp_norm;                                     // Normalized exponent
prod_rexp_t           exp_rnd_calc;                                 // Exponent limited bigger than smallest exponent

// Coarse window data
renorm_window_t       coarse_window;                                // Windowed mantissa
renorm_fine_off_t     fine_offset;                                  // Fine bit offset to select
logic                 coarse_sticky;                                // Coarse sticky

// Compute the exponent limit independently of the leading group.
assign exp_base_calc         = renorm_calc_t'(exp_base_in);

// Normalize the exponent
assign exp_norm              = exp_base_calc + renorm_calc_t'(lead_hi) - renorm_calc_t'(SUM_MSB_IDX);

`GENERATE_START
if (EN_FTZ_MODE == BOOL_FALSE) begin : g_prec_renorm_ctrl
    // Lower-bound bit index of coarse window
    // Note: If we want to put bit h to MSB of mantissa (normalized),
    //       the exponent should be exp_base + h - FULL_PROD_WIDTH.
    //       And the IEEE754 requires exponent >= 1, so that
    //           h >= FULL_PROD_WIDTH + 1 - exp_base
    //       so, this is the lower-bound of h
    assign limit_hi              = renorm_calc_t'(SUM_MSB_IDX + 1) - exp_base_calc;

    // Limit the exponent to 1 to process de-normalized number at next stage
    assign exp_rnd_calc          = (exp_norm < renorm_calc_t'(1)) ?
        prod_rexp_t'(1) :
        prod_rexp_t'(exp_norm[REXP_SUM_WIDTH - 1:0]);
end : g_prec_renorm_ctrl
else begin : g_ftz_renorm_ctrl
    assign limit_hi              = '0;
    assign exp_rnd_calc          = prod_rexp_t'(exp_norm[REXP_SUM_WIDTH - 1:0]);
end : g_ftz_renorm_ctrl
`GENERATE_END
`GENERATE_END

// Coarse window selection (mutliple-bit group) and
// do fine renormalization in the next stage.
hsf3_renorm_coarse_sft #(
    .MANTISSA_WIDTH (MANTISSA_WIDTH   ),
    .WINDOW_HI_WIDTH(RENORM_CALC_WIDTH),
    .SUM_WIDTH      (SUM_WIDTH        ),
    .EN_FTZ_MODE    (EN_FTZ_MODE      )
)
renorm_coarse_sft_inst
(
    .mant_sum_in      (mant_sum_in  ),
    .limit_hi_in      (limit_hi     ),
    .coarse_window_out(coarse_window),
    .fine_offset_out  (fine_offset  ),
    .coarse_sticky_out(coarse_sticky),
    .lead_hi_out      (lead_hi      )
);

// Output selection
always_comb begin : out_mux
    if (flags_in.result_pass) begin
        // Place the bypass mantissa and zero G/R at fine offset zero.
        coarse_window_out = renorm_window_t'(
            {1'b1, mant_sum_in[MANTISSA_WIDTH - 1:0], 2'b00});
        fine_offset_out   = '0;
        coarse_sticky_out = 1'b0;
        exp_rnd_out       = exp_base_in;
    end
    else begin
        coarse_window_out = coarse_window;
        fine_offset_out   = fine_offset;
        coarse_sticky_out = coarse_sticky;
        exp_rnd_out       = exp_rnd_calc;
    end
end : out_mux

// Exact zero determination
assign flags_out.exact_zero  = !flags_in.result_pass && lead_hi[LEAD_IDX_WIDTH - 1];

// Pass the flags
always_comb begin : pass_flags
    flags_out.result_pass = flags_in.result_pass;
    flags_out.result_sign = flags_in.result_sign;
    flags_out.pass_inf    = flags_in.pass_inf;
    flags_out.pass_nan    = flags_in.pass_nan;
end : pass_flags

endmodule : hsf3_renorm
