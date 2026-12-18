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
// FILE NAME: hsf3_preproc_s2.sv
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
// PURPOSE: Part II of operand preprocessing unit (Preproc) for pipelined FMA.
//          Subnormal left-shifting, real exponent extraction, and product exponent sum.
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE       DESCRIPTION                 DEFAULT VALUE
// MUL_EXPONENT_WIDTH  1-32        Multiplier exponent width   8
// MUL_MANTISSA_WIDTH  1-128       Multiplier mantissa width   23
// ACC_EXPONENT_WIDTH  1-32        Accumulator exponent width  8
// ACC_MANTISSA_WIDTH  1-128       Accumulator mantissa width  23
// EN_DAZ_MODE         BOOL_FALSE/ Enable DAZ mode             BOOL_FALSE
//                     BOOL_TRUE
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hsf3_macros.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Part (stage) II of operand preprocessing unit (Preproc) for pipelined FMA
module hsf3_preproc_s2
import hsf3_typedef_pkg::*;
import hs_ifr_misc_typedefs_pkg::*;
#(
    parameter int    MUL_EXPONENT_WIDTH = 8,
    parameter int    MUL_MANTISSA_WIDTH = 23,
    parameter int    ACC_EXPONENT_WIDTH = 8,
    parameter int    ACC_MANTISSA_WIDTH = 23,
    parameter bool_e EN_DAZ_MODE        = BOOL_FALSE,
    `LP_MODULE int MUL_LZC_WIDTH  = hsf3_lzc_width(MUL_MANTISSA_WIDTH),
    `LP_MODULE int ACC_LZC_WIDTH  = hsf3_lzc_width(ACC_MANTISSA_WIDTH),
    `LP_MODULE int REXP_MUL_WIDTH = hsf3_rexp_width(MUL_EXPONENT_WIDTH, MUL_MANTISSA_WIDTH),
    `LP_MODULE int REXP_ACC_WIDTH = hsf3_rexp_width(ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int REXP_SUM_WIDTH = hsf3_rexp_sum_width(
            MUL_EXPONENT_WIDTH, MUL_MANTISSA_WIDTH, ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH)
)
(
    // Input from Preproc S1
    input  logic        [MUL_MANTISSA_WIDTH:0]     ext_mant_a_in,
    input  logic        [MUL_MANTISSA_WIDTH:0]     ext_mant_b_in,
    input  logic        [ACC_MANTISSA_WIDTH:0]     ext_mant_c_in,
    input  logic        [MUL_EXPONENT_WIDTH - 1:0] exp_a_in,
    input  logic        [MUL_EXPONENT_WIDTH - 1:0] exp_b_in,
    input  logic        [ACC_EXPONENT_WIDTH - 1:0] exp_c_in,
    input  logic        [MUL_LZC_WIDTH - 1:0]      lzc_a_in,
    input  logic        [MUL_LZC_WIDTH - 1:0]      lzc_b_in,
    input  logic        [ACC_LZC_WIDTH - 1:0]      lzc_c_in,
    input  preproc_s1_flags_s                      flags_in,

    // Pre-normalized operands and exponents for MALU
    output logic        [MUL_MANTISSA_WIDTH:0]     mant_a_out,
    output logic        [MUL_MANTISSA_WIDTH:0]     mant_b_out,
    output logic        [ACC_MANTISSA_WIDTH:0]     mant_c_out,
    output logic signed [REXP_SUM_WIDTH - 1:0]     prod_exp_out,
    output logic signed [REXP_ACC_WIDTH - 1:0]     c_exp_or_pass_out,
    output preproc_flags_s                         flags_out
);

`HSF3_EXT_MANT_TYPEDEF_NAMED(mul_ext_mant_t, MUL_MANTISSA_WIDTH);
`HSF3_EXT_MANT_TYPEDEF_NAMED(acc_ext_mant_t, ACC_MANTISSA_WIDTH);

typedef logic        [MUL_LZC_WIDTH - 1:0]  mul_lzc_t;
typedef logic        [ACC_LZC_WIDTH - 1:0]  acc_lzc_t;
typedef logic signed [REXP_MUL_WIDTH - 1:0] mul_rexp_t;
typedef logic signed [REXP_ACC_WIDTH - 1:0] acc_rexp_t;

// Real exponents
mul_rexp_t rexp_a;
mul_rexp_t rexp_b;
acc_rexp_t rexp_c;

`GENERATE_START
if (EN_DAZ_MODE == BOOL_FALSE) begin : g_precision_mode_norm
    // Force normalized mantissa
    // For numbers already normalized (or bypass C with lzc_c_in == 0), pass through unchanged.
    // For denormalized numbers, left shift mantissa so MSB becomes 1.
    hsf3_lshift #(
        .DATA_WIDTH      ($bits(mul_ext_mant_t)),
        .SFT_AMOUNT_WIDTH($bits(mul_lzc_t)     )
    )
    denorm_mant_a_lsft_inst
    (
        .data_in (ext_mant_a_in),
        .sft_in  (lzc_a_in     ),
        .data_out(mant_a_out   )
    );

    hsf3_lshift #(
        .DATA_WIDTH      ($bits(mul_ext_mant_t)),
        .SFT_AMOUNT_WIDTH($bits(mul_lzc_t)     )
    )
    denorm_mant_b_lsft_inst
    (
        .data_in (ext_mant_b_in),
        .sft_in  (lzc_b_in     ),
        .data_out(mant_b_out   )
    );

    hsf3_lshift #(
        .DATA_WIDTH      ($bits(acc_ext_mant_t)),
        .SFT_AMOUNT_WIDTH($bits(acc_lzc_t)     )
    )
    denorm_mant_c_lsft_inst
    (
        .data_in (ext_mant_c_in),
        .sft_in  (lzc_c_in     ),
        .data_out(mant_c_out   )
    );

    // Exponent extract
    hsf3_exp_extract #(
        .EXPONENT_WIDTH(MUL_EXPONENT_WIDTH),
        .LZC_WIDTH     (MUL_LZC_WIDTH     )
    )
    exp_a_extract_inst
    (
        .exp_in   (exp_a_in            ),
        .denorm_in(flags_in.op_a_denorm),
        .lzc_in   (lzc_a_in            ),
        .real_exp (rexp_a              )
    );

    hsf3_exp_extract #(
        .EXPONENT_WIDTH(MUL_EXPONENT_WIDTH),
        .LZC_WIDTH     (MUL_LZC_WIDTH     )
    )
    exp_b_extract_inst
    (
        .exp_in   (exp_b_in            ),
        .denorm_in(flags_in.op_b_denorm),
        .lzc_in   (lzc_b_in            ),
        .real_exp (rexp_b              )
    );

    hsf3_exp_extract #(
        .EXPONENT_WIDTH(ACC_EXPONENT_WIDTH),
        .LZC_WIDTH     (ACC_LZC_WIDTH     )
    )
    exp_c_extract_inst
    (
        .exp_in   (exp_c_in            ),
        .denorm_in(flags_in.op_c_denorm),
        .lzc_in   (lzc_c_in            ),
        .real_exp (rexp_c              )
    );
end : g_precision_mode_norm
else begin : g_daz_mode_direct
    // For linter: avoid unused bits in DAZ mode
    logic _unused_daz_ok;

    assign rexp_a          = mul_rexp_t'({1'b0, exp_a_in});
    assign rexp_b          = mul_rexp_t'({1'b0, exp_b_in});
    assign rexp_c          = acc_rexp_t'({1'b0, exp_c_in});

    always_comb begin : pass_mants
        mant_a_out = ext_mant_a_in;
        mant_b_out = ext_mant_b_in;
        mant_c_out = ext_mant_c_in;
    end : pass_mants

    assign _unused_daz_ok  = &{1'b0, lzc_a_in, lzc_b_in, lzc_c_in,
            flags_in.op_a_denorm, flags_in.op_b_denorm, flags_in.op_c_denorm};
end : g_daz_mode_direct
`GENERATE_END

assign c_exp_or_pass_out = rexp_c;

// Exponent summary (folds C alignment anchor offset and MUL->ACC bias conversion)
hsf3_exp_sum #(
    .MUL_EXPONENT_WIDTH(MUL_EXPONENT_WIDTH    ),
    .ACC_EXPONENT_WIDTH(ACC_EXPONENT_WIDTH    ),
    .REXP_MUL_WIDTH    (REXP_MUL_WIDTH        ),
    .EXP_SUM_WIDTH     (REXP_SUM_WIDTH        ),
    .EXTRA_OFFSET      (ACC_MANTISSA_WIDTH + 4)
)
rexp_sum_inst
(
    .rexp_a_in(rexp_a      ),
    .rexp_b_in(rexp_b      ),
    .prod_exp (prod_exp_out)
);

// Pass flags to MALU
always_comb begin : pass_flags
    flags_out.prod_sign   = flags_in.prod_sign;
    flags_out.c_sign      = flags_in.c_sign;
    flags_out.c_zero      = flags_in.c_zero;
    flags_out.result_pass = flags_in.result_pass;
    flags_out.pass_inf    = flags_in.pass_inf;
    flags_out.pass_nan    = flags_in.pass_nan;
end : pass_flags

endmodule : hsf3_preproc_s2
