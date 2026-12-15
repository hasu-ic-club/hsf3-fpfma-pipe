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
// FILE NAME: hsf3_renorm_s1.sv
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
// PURPOSE: Part (stage) I of result renormalization unit (Renorm)
//          for pipelined FMA.
//          This module will check leading zeros of padded summary, get
//          informations for determine coarse window of renorm shifting.
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME  RANGE           DESCRIPTION             DEFAULT VALUE
// EXPONENT_WIDTH  1-32            Exponent bit width      8
// MANTISSA_WIDTH  1-128           Mantissa bit width      23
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

// Part (stage) I of result renormalization unit (Renorm) for pipelined FMA.
module hsf3_renorm_s1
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
    `LP_MODULE int GROUP_SIZE          = 1 << RENORM_FINE_OFF_W,
    `LP_MODULE int PAD_LOW             = MANTISSA_WIDTH + 2,
    `LP_MODULE int VALID_WINDOW_COUNT  = (EN_FTZ_MODE == BOOL_TRUE) ? SUM_WIDTH : (SUM_WIDTH + PAD_LOW),
    `LP_MODULE int GROUP_COUNT         = (VALID_WINDOW_COUNT + GROUP_SIZE - 1) / GROUP_SIZE,
    `LP_MODULE int LEAD_GROUP_COUNT    = (SUM_WIDTH + GROUP_SIZE - 1) / GROUP_SIZE,
    // The bank size is a power of two so the group index can be split into two fields.
    `LP_MODULE int CANDIDATE_PER_BANK  = 4,
    `LP_MODULE int CANDIDATE_IDX_WIDTH = $clog2(CANDIDATE_PER_BANK),
    `LP_MODULE int GROUP_IDX_WIDTH     = (GROUP_COUNT > CANDIDATE_PER_BANK) ? $clog2(GROUP_COUNT) : CANDIDATE_IDX_WIDTH,
    `LP_MODULE int LEAD_IDX_WIDTH      = $clog2(SUM_WIDTH + 1) + 1
)
(
    input  logic        [SUM_WIDTH - 1:0]       mant_sum_in,
    input  logic signed [REXP_SUM_WIDTH - 1:0]  exp_base_in,
    input  aalu_flags_s                         flags_in,

    output logic        [SUM_WIDTH - 1:0]       mant_sum_out,
    output logic signed [REXP_SUM_WIDTH - 1:0]  exp_base_out,
    output logic        [GROUP_IDX_WIDTH - 1:0] group_sel_out,
    output renorm_fine_off_t                    fine_offset_out,
    output logic signed [LEAD_IDX_WIDTH - 1:0]  lead_hi_out,
    output renorm_s1_flags_s                    flags_out
);

localparam int        LEAD_PAD_HIGH                         = LEAD_GROUP_COUNT * GROUP_SIZE - SUM_WIDTH;
localparam int        PADDED_SUM_WIDTH                      = LEAD_PAD_HIGH + SUM_WIDTH;
localparam int        SUM_MSB_IDX                           = SUM_WIDTH - 1;
localparam int        RENORM_CALC_WIDTH                     = REXP_SUM_WIDTH + 1;

typedef logic [LEAD_GROUP_COUNT - 1:0] lead_grp_t;
typedef logic [PADDED_SUM_WIDTH - 1:0] padded_sum_t;
typedef logic [GROUP_IDX_WIDTH - 1:0] grp_idx_t;
typedef logic signed [LEAD_IDX_WIDTH - 1:0] lead_idx_t;
typedef logic signed [RENORM_CALC_WIDTH - 1:0] renorm_calc_t;

// Padded summary mantissa
padded_sum_t          padded_sum;

// Leading bit detection
//  Non-zero flag for each mantissa group
lead_grp_t            lead_nonzero;
//  Most non-zero group flag (One-hot)
lead_grp_t            lead_selected;
//  Most 1 bit position in each group
renorm_fine_off_t     lead_group_offset  [LEAD_GROUP_COUNT];
//  Most non-zero group index
grp_idx_t             lead_group;
//  Most 1 bit position in most non-zero group
renorm_fine_off_t     lead_offset;
//  Mantissa contains at least one set bit
logic                 lead_valid;

logic                 window_empty;

// Pass mantissa summary and exponent base
always_comb begin : pass_data
    mant_sum_out = mant_sum_in;
    exp_base_out = exp_base_in;
end : pass_data

// Pad the summary mantissa
// Note: We should use padded bits to select continous window from mantissa
//       for ANY selectable group
`GENERATE_START
if (LEAD_PAD_HIGH > 0) begin : g_pad_high
    assign padded_sum             = {{LEAD_PAD_HIGH{1'b0}}, mant_sum_in};
end : g_pad_high
else begin : g_no_pad_high
    assign padded_sum             = mant_sum_in;
end : g_no_pad_high
`GENERATE_END

// Generate lead groups
// Select the higher group before comparing offsets within the same group.
assign lead_valid             = |lead_nonzero;

`GENERATE_START
for (genvar group_id = 0; group_id < LEAD_GROUP_COUNT; group_id++) begin : g_lead_group
    // Each group
    logic [GROUP_SIZE - 1:0] group_bits;

    // Extract group data from original summary mantissa
    assign group_bits              = padded_sum[group_id * GROUP_SIZE +: GROUP_SIZE];

    // Select most non-zero group
    // Indicate this group has 1
    assign lead_nonzero[group_id]  = |group_bits;

    // Select current group when
    // all groups located left than current group are zero
    assign lead_selected[group_id] = lead_nonzero[group_id] &&
        !(|(lead_nonzero >> (group_id + 1)));

    // Extract the precision bit offset of most 1 bit in the group
    always_comb begin : encode_lead_offset
        lead_group_offset[group_id] = '0;

        for (int bit_id = GROUP_SIZE - 1; bit_id >= 0; bit_id--) begin
            if (group_bits[bit_id]) begin
                lead_group_offset[group_id] = renorm_fine_off_t'(bit_id);
                break;
            end
        end
    end : encode_lead_offset
end : g_lead_group
`GENERATE_END

// Generate group indexes
always_comb begin : encode_lead_group
    lead_group  = '0;
    lead_offset = '0;

    for (int group_id = 0; group_id < LEAD_GROUP_COUNT; group_id++) begin
        lead_group  |= lead_selected[group_id] ? grp_idx_t'(group_id) : '0;
        lead_offset |= lead_selected[group_id] ? lead_group_offset[group_id] : '0;
    end
end : encode_lead_group

// Output the most 1 bit location of mantissa
assign lead_hi_out            = lead_valid ? lead_idx_t'({lead_group, lead_offset}) : '1;

// Select window
`GENERATE_START
if (EN_FTZ_MODE == BOOL_FALSE) begin : g_prec_window_sel
    // Exponent limit
    renorm_calc_t         exp_base_calc;
    //  Lower-bound bit index of coarse window
    renorm_calc_t         limit_hi;

    // Exponent limit decode
    grp_idx_t             limit_group;       // Limited lower bound group
    renorm_fine_off_t     limit_offset;      // Offset in corresponding group
    logic                 limit_past_window; // Indicate the lower bound is passed the selectable window
    logic                 limit_valid;       // Exponent lower bound group valid

    // Window selection control
    logic                 take_limit_group;  // Use lower bound group as coarse window

    //  Use lower bound group's in-group offset for coarse window
    //  Note: This can be set when lower bound group is same as the lead group
    //        We should confirm the offset of most 1 bit is not at left of bound
    logic                 take_limit_offset;

    // Compute the exponent limit independently of the leading group.
    assign exp_base_calc          = renorm_calc_t'(exp_base_in);

    // Lower-bound bit index of coarse window
    // Note: If we want to put bit h to MSB of mantissa (normalized),
    //       the exponent should be exp_base + h - FULL_PROD_WIDTH.
    //       And the IEEE754 requires exponent >= 1, so that
    //           h >= FULL_PROD_WIDTH + 1 - exp_base
    //       so, this is the lower-bound of h
    assign limit_hi          = renorm_calc_t'(SUM_MSB_IDX + 1) - exp_base_calc;

    // Assign which group is the lower bound in
    assign limit_group            = grp_idx_t'($unsigned(limit_hi) >> RENORM_FINE_OFF_W);
    assign limit_offset           = renorm_fine_off_t'(limit_hi);

    assign limit_past_window      = (limit_hi >= $bits(limit_hi)'(VALID_WINDOW_COUNT));
    assign limit_valid            = !limit_hi[RENORM_CALC_WIDTH - 1] && !limit_past_window;

    // Determine which group (generated by lead of limited by exponent)
    // should be the coarse window
    assign take_limit_group       = limit_valid && (!lead_valid || (limit_group > lead_group));
    assign take_limit_offset      = take_limit_group ||
        (limit_valid && lead_valid && (limit_group == lead_group) && (limit_offset > lead_offset));

    // Select the valid window
    assign group_sel_out          = take_limit_group ? limit_group : lead_group;
    assign window_empty           = limit_past_window || (!lead_valid && !limit_valid);
    assign fine_offset_out        = window_empty ? '0 : (take_limit_offset ? limit_offset : lead_offset);
end : g_prec_window_sel
else begin : g_ftz_window_sel
    assign group_sel_out          = lead_group;
    assign window_empty           = !lead_valid;
    assign fine_offset_out        = window_empty ? '0 : lead_offset;
end : g_ftz_window_sel
`GENERATE_END

assign flags_out.window_empty = window_empty;

// Pass flags
always_comb begin : pass_flags
    flags_out.result_pass = flags_in.result_pass;
    flags_out.result_sign = flags_in.result_sign;
    flags_out.pass_inf    = flags_in.pass_inf;
    flags_out.pass_nan    = flags_in.pass_nan;
end : pass_flags

endmodule : hsf3_renorm_s1
