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
// FILE NAME: hsf3_renorm_s2.sv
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
// PURPOSE: Part (stage) II of result renormalization unit (Renorm)
//          for pipelined FMA.
//          This module will extract coarse window for renormalization shifting,
//          and calculate the normalized exponent.
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE       DESCRIPTION                 DEFAULT VALUE
// MUL_EXPONENT_WIDTH  1-32        Multiplier exponent width   8
// MUL_MANTISSA_WIDTH  1-128       Multiplier mantissa width   23
// ACC_EXPONENT_WIDTH  1-32        Accumulator exponent width  8
// ACC_MANTISSA_WIDTH  1-128       Accumulator mantissa width  23
// EN_FTZ_MODE         BOOL_FALSE/ Enable FTZ mode             BOOL_FALSE
//                     BOOL_TRUE
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hsf3_macros.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Part (stage) II of result renormalization unit (Renorm) for pipelined FMA.
module hsf3_renorm_s2
import hsf3_typedef_pkg::*;
import hs_ifr_misc_typedefs_pkg::*;
#(
    parameter int             MUL_EXPONENT_WIDTH = 8,
    parameter int             MUL_MANTISSA_WIDTH = 23,
    parameter int             ACC_EXPONENT_WIDTH = 8,
    parameter int             ACC_MANTISSA_WIDTH = 23,
    parameter bool_e          EN_FTZ_MODE        = BOOL_FALSE,
    `LP_MODULE int REXP_SUM_WIDTH      = hsf3_rexp_sum_width(
        MUL_EXPONENT_WIDTH, MUL_MANTISSA_WIDTH, ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int SUM_WIDTH           = hsf3_sum_width(MUL_MANTISSA_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int EXT_MANT_WIDTH      = ACC_MANTISSA_WIDTH + 1,
    `LP_MODULE int WINDOW_WIDTH        = EXT_MANT_WIDTH + RENORM_WIN_EXT_BITS,
    `LP_MODULE int GROUP_SIZE          = 1 << RENORM_FINE_OFF_W,
    `LP_MODULE int PAD_LOW             = ACC_MANTISSA_WIDTH + 2,
    `LP_MODULE int VALID_WINDOW_COUNT  = (EN_FTZ_MODE == BOOL_TRUE) ? SUM_WIDTH : (SUM_WIDTH + PAD_LOW),
    `LP_MODULE int GROUP_COUNT         = (VALID_WINDOW_COUNT + GROUP_SIZE - 1) / GROUP_SIZE,
    // The bank size is a power of two so the group index can be split into two fields.
    `LP_MODULE int CANDIDATE_PER_BANK  = 4,
    `LP_MODULE int CANDIDATE_IDX_WIDTH = $clog2(CANDIDATE_PER_BANK),
    `LP_MODULE int GROUP_IDX_WIDTH     = (GROUP_COUNT > CANDIDATE_PER_BANK) ? $clog2(GROUP_COUNT) : CANDIDATE_IDX_WIDTH,
    `LP_MODULE int LEAD_IDX_WIDTH      = $clog2(SUM_WIDTH + 1) + 1
)
(
    input  logic        [SUM_WIDTH - 1:0]       mant_sum_in,
    input  logic signed [REXP_SUM_WIDTH - 1:0]  exp_base_in,
    input  logic        [GROUP_IDX_WIDTH - 1:0] group_sel_in,
    input  renorm_fine_off_t                    fine_offset_in,
    input  logic signed [LEAD_IDX_WIDTH - 1:0]  lead_hi_in,
    input  renorm_s1_flags_s                    flags_in,

    output logic        [WINDOW_WIDTH - 1:0]    coarse_window_out,
    output renorm_fine_off_t                    fine_offset_out,
    output logic                                coarse_sticky_out,
    output logic signed [REXP_SUM_WIDTH - 1:0]  exp_rnd_out,
    output renorm_flags_s                       flags_out
);

localparam int  PAD_HIGH               = GROUP_COUNT * GROUP_SIZE - SUM_WIDTH;
localparam int  PADDED_SUM_WIDTH       = PAD_HIGH + SUM_WIDTH + PAD_LOW;
localparam int  BANK_COUNT             = (GROUP_COUNT + CANDIDATE_PER_BANK - 1) / CANDIDATE_PER_BANK;
localparam int  SUM_MSB_IDX            = SUM_WIDTH - 1;
localparam int  RENORM_CALC_WIDTH      = REXP_SUM_WIDTH + 1;

typedef logic [PADDED_SUM_WIDTH - 1:0] padded_sum_t;
typedef logic signed [REXP_SUM_WIDTH - 1:0] prod_rexp_t;
typedef logic signed [RENORM_CALC_WIDTH - 1:0] renorm_calc_t;
typedef logic [WINDOW_WIDTH - 1:0] renorm_window_t;

typedef struct packed
{
    logic [WINDOW_WIDTH - 1:0] window;
    logic                      sticky;
} coarse_data_s;

// Padded summary mantissa
padded_sum_t    padded_sum;

// Lead valid
logic           lead_valid;

// Coarse window data path
coarse_data_s   bank_data [BANK_COUNT];
coarse_data_s   selected_data;

renorm_window_t coarse_window;
logic           coarse_sticky;

// Pre-round exponent
renorm_calc_t   exp_base_calc;
//  Normalized exponent
renorm_calc_t   exp_norm;
//  Exponent limited bigger than smallest exponent
prod_rexp_t     exp_rnd_calc;

// Pad the summary mantissa
// Note: We should use padded bits to select continous window from mantissa
//       for ANY selectable group
`GENERATE_START
if (PAD_HIGH > 0) begin : g_pad_high
    assign padded_sum        = {{PAD_HIGH{1'b0}}, mant_sum_in, {PAD_LOW{1'b0}}};
end : g_pad_high
else begin : g_no_pad_high
    assign padded_sum        = {mant_sum_in, {PAD_LOW{1'b0}}};
end : g_no_pad_high
`GENERATE_END

assign lead_valid            = !lead_hi_in[LEAD_IDX_WIDTH - 1];

// Generate all banks (full mantissa window) from padded mantissa for select
// Each bank groups CANDIDATE_PER_BANK candidates. Each valid candidate holds a
// contiguous coarse window from padded_sum and a sticky bit for the bits below it.

// We select the candidate of each bank by low bits of group_sel.
// The high bits select the final bank when multiple banks are present.
// It's a 2-level mux for coarse windows
`GENERATE_START
for (genvar bank_id = 0; bank_id < BANK_COUNT; bank_id++) begin : gen_bank
    coarse_data_s candidate [CANDIDATE_PER_BANK];

    for (genvar digit = 0; digit < CANDIDATE_PER_BANK; digit++) begin : gen_candidate
        localparam int GROUP = CANDIDATE_PER_BANK * bank_id + digit;
        localparam int BASE  = GROUP * GROUP_SIZE;

        if (GROUP < GROUP_COUNT) begin : gen_valid_group
            assign candidate[digit].window = padded_sum[BASE +: WINDOW_WIDTH];

            // All bits below this group's window are sticky for every fine offset.
            if (BASE <= PAD_LOW) begin : gen_zero_prefix
                assign candidate[digit].sticky = 1'b0;
            end : gen_zero_prefix
            else begin : gen_nonempty_prefix
                assign candidate[digit].sticky = |padded_sum[BASE - 1:PAD_LOW];
            end : gen_nonempty_prefix
        end : gen_valid_group
        else begin : gen_unused_group
            assign candidate[digit]        = '0;
        end : gen_unused_group
    end : gen_candidate

    assign bank_data[bank_id] = candidate[group_sel_in[CANDIDATE_IDX_WIDTH - 1:0]];
end : gen_bank
`GENERATE_END

`GENERATE_START
// Take the final selected window (selected bank)
if (BANK_COUNT == 1) begin : gen_single_bank
    assign selected_data     = flags_in.window_empty ? '0 : bank_data[0];
end : gen_single_bank
else begin : gen_multiple_banks
    typedef logic [GROUP_IDX_WIDTH - CANDIDATE_IDX_WIDTH - 1:0] bank_idx_t;

    coarse_data_s masked_bank_data [BANK_COUNT];

    // Mask invalid banks before combining their windows and sticky bits.
    for (genvar bank_id = 0; bank_id < BANK_COUNT; bank_id++) begin : gen_bank_mask
        logic bank_selected;

        assign bank_selected             = !flags_in.window_empty &&
            (group_sel_in[GROUP_IDX_WIDTH - 1:CANDIDATE_IDX_WIDTH] == bank_idx_t'(bank_id));
        assign masked_bank_data[bank_id] = bank_selected ? bank_data[bank_id] : '0;
    end : gen_bank_mask

    always_comb begin : combine_banks
        selected_data = '0;

        for (int bank_id = 0; bank_id < BANK_COUNT; bank_id++) begin
            selected_data |= masked_bank_data[bank_id];
        end
    end : combine_banks
end : gen_multiple_banks
`GENERATE_END

// Coarse window output
`GENERATE_START
assign coarse_window         = selected_data.window;

if (EN_FTZ_MODE == BOOL_FALSE) begin : g_prec_window_out
    assign coarse_sticky     = flags_in.window_empty ? lead_valid : selected_data.sticky;
end : g_prec_window_out
else begin : g_ftz_window_out
    assign coarse_sticky     = selected_data.sticky;
end : g_ftz_window_out
`GENERATE_END

// Normalize the exponent
assign exp_base_calc         = renorm_calc_t'(exp_base_in);
assign exp_norm              = exp_base_calc + renorm_calc_t'(lead_hi_in) - renorm_calc_t'(SUM_MSB_IDX);

`GENERATE_START
if (EN_FTZ_MODE == BOOL_FALSE) begin : g_prec_exp_round
    // Limit the exponent to 1 to process de-normalized number at next stage
    assign exp_rnd_calc      = (exp_norm < renorm_calc_t'(1)) ?
        prod_rexp_t'(1) :
        prod_rexp_t'(exp_norm[REXP_SUM_WIDTH - 1:0]);
end : g_prec_exp_round
else begin : g_ftz_exp_round
    // For linter
    logic _unused_ok;

    assign exp_rnd_calc      = prod_rexp_t'(exp_norm[REXP_SUM_WIDTH - 1:0]);

    // For linter
    assign _unused_ok        = &{1'b0, exp_norm[RENORM_CALC_WIDTH - 1]};
end : g_ftz_exp_round
`GENERATE_END

// Output selection
always_comb begin : out_mux
    if (flags_in.result_pass) begin
        // Place the bypass mantissa and zero G/R at fine offset zero.
        coarse_window_out = renorm_window_t'(
            {1'b1, mant_sum_in[ACC_MANTISSA_WIDTH - 1:0], 2'b00});
        fine_offset_out   = '0;
        coarse_sticky_out = 1'b0;
        exp_rnd_out       = exp_base_in;
    end
    else begin
        coarse_window_out = coarse_window;
        fine_offset_out   = fine_offset_in;
        coarse_sticky_out = coarse_sticky;
        exp_rnd_out       = exp_rnd_calc;
    end
end : out_mux

// Exact zero determination
assign flags_out.exact_zero  = !flags_in.result_pass && !lead_valid;

// Pass the flags
always_comb begin : pass_flags
    flags_out.result_pass = flags_in.result_pass;
    flags_out.result_sign = flags_in.result_sign;
    flags_out.pass_inf    = flags_in.pass_inf;
    flags_out.pass_nan    = flags_in.pass_nan;
end : pass_flags

endmodule : hsf3_renorm_s2
