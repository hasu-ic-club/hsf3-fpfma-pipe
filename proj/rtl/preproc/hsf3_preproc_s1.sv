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
// FILE NAME: hsf3_preproc_s1.sv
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
// PURPOSE: Part I of operand preprocessing unit (Preproc) for pipelined FMA.
//          DAZ masking, special-value classification, hidden-bit extension, and LZC.
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE           DESCRIPTION                 DEFAULT VALUE
// MUL_EXPONENT_WIDTH  1-32            Multiplier exponent width   8
// MUL_MANTISSA_WIDTH  1-128           Multiplier mantissa width   23
// ACC_EXPONENT_WIDTH  1-32            Accumulator exponent width  8
// ACC_MANTISSA_WIDTH  1-128           Accumulator mantissa width  23
// FP_ROUND_MODE       fp_round_mode_e Floating point rounding     FP_ROUND_MODE_TIES_TO_EVEN
//                                     mode
// EN_DAZ_MODE         BOOL_FALSE/     Enable DAZ mode             BOOL_FALSE
//                     BOOL_TRUE
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hsf3_macros.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Part (stage) I of operand preprocessing unit (Preproc) for pipelined FMA
module hsf3_preproc_s1
import hsf3_typedef_pkg::*;
import hs_ifr_misc_typedefs_pkg::*;
#(
    parameter int             MUL_EXPONENT_WIDTH = 8,
    parameter int             MUL_MANTISSA_WIDTH = 23,
    parameter int             ACC_EXPONENT_WIDTH = 8,
    parameter int             ACC_MANTISSA_WIDTH = 23,
    parameter fp_round_mode_e FP_ROUND_MODE      = FP_ROUND_MODE_TIES_TO_EVEN,
    parameter bool_e          EN_DAZ_MODE        = BOOL_FALSE,
    `LP_MODULE int MUL_OP_WIDTH  = hsf3_op_width(MUL_EXPONENT_WIDTH, MUL_MANTISSA_WIDTH),
    `LP_MODULE int ACC_OP_WIDTH  = hsf3_op_width(ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH),
    `LP_MODULE int MUL_LZC_WIDTH = hsf3_lzc_width(MUL_MANTISSA_WIDTH),
    `LP_MODULE int ACC_LZC_WIDTH = hsf3_lzc_width(ACC_MANTISSA_WIDTH)
)
(
    // Input operands
    input  logic [MUL_OP_WIDTH - 1:0]       op_a_in,
    input  logic [MUL_OP_WIDTH - 1:0]       op_b_in,
    input  logic [ACC_OP_WIDTH - 1:0]       op_c_in,

    // Output to Preproc S2
    output logic [MUL_MANTISSA_WIDTH:0]     ext_mant_a_out,
    output logic [MUL_MANTISSA_WIDTH:0]     ext_mant_b_out,
    output logic [ACC_MANTISSA_WIDTH:0]     ext_mant_c_out,
    output logic [MUL_EXPONENT_WIDTH - 1:0] exp_a_out,
    output logic [MUL_EXPONENT_WIDTH - 1:0] exp_b_out,
    output logic [ACC_EXPONENT_WIDTH - 1:0] exp_c_out,
    output logic [MUL_LZC_WIDTH - 1:0]      lzc_a_out,
    output logic [MUL_LZC_WIDTH - 1:0]      lzc_b_out,
    output logic [ACC_LZC_WIDTH - 1:0]      lzc_c_out,
    output preproc_s1_flags_s               flags_out
);

`HSF3_FP_TYPEDEF_NAMED(mul_fp_s, MUL_EXPONENT_WIDTH, MUL_MANTISSA_WIDTH);
`HSF3_FP_TYPEDEF_NAMED(acc_fp_s, ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH);
`HSF3_EXT_MANT_TYPEDEF_NAMED(mul_ext_mant_t, MUL_MANTISSA_WIDTH);
`HSF3_EXT_MANT_TYPEDEF_NAMED(acc_ext_mant_t, ACC_MANTISSA_WIDTH);

typedef logic [MUL_LZC_WIDTH - 1:0] mul_lzc_t;
typedef logic [ACC_LZC_WIDTH - 1:0] acc_lzc_t;

// For linter: avoid unused bits
logic          _unused_ok;

// FP format structure
mul_fp_s       op_a_fp;
mul_fp_s       op_b_fp;
acc_fp_s       op_c_fp;
acc_fp_s       pass_result;

// Effective operands (for DAZ mode)
mul_fp_s       op_a_eff_fp;
mul_fp_s       op_b_eff_fp;
acc_fp_s       op_c_eff_fp;

// Extended mantissa
mul_ext_mant_t ext_mant_a;
mul_ext_mant_t ext_mant_b;
acc_ext_mant_t ext_mant_c;

// Operand and product classification
logic          op_a_denorm;
logic          op_b_denorm;
logic          op_c_denorm;
logic          op_c_nan;
logic          op_c_inf;
logic          op_c_zero;
logic          prod_nan;
logic          prod_inf;
logic          prod_zero;
logic          prod_sign;
logic          result_pass;

// LZC results
mul_lzc_t      lzc_mant_a;
mul_lzc_t      lzc_mant_b;
acc_lzc_t      lzc_mant_c;

// Assign input operands to FP format
assign op_a_fp               = mul_fp_s'(op_a_in);
assign op_b_fp               = mul_fp_s'(op_b_in);
assign op_c_fp               = acc_fp_s'(op_c_in);

`GENERATE_START
if (EN_DAZ_MODE == BOOL_FALSE) begin : g_prec_input_pass
    assign op_a_eff_fp = op_a_fp;
    assign op_b_eff_fp = op_b_fp;
    assign op_c_eff_fp = op_c_fp;
end : g_prec_input_pass
else begin : g_daz_input_mask
    assign op_a_eff_fp = (|op_a_fp.exp) ?
        op_a_fp : '{sign: op_a_fp.sign, exp: '0, mantissa: '0};
    assign op_b_eff_fp = (|op_b_fp.exp) ?
        op_b_fp : '{sign: op_b_fp.sign, exp: '0, mantissa: '0};
    assign op_c_eff_fp = (|op_c_fp.exp) ?
        op_c_fp : '{sign: op_c_fp.sign, exp: '0, mantissa: '0};
end : g_daz_input_mask
`GENERATE_END

// Classify A and B and resolve special values of their product.
hsf3_mul_sp_result_gen #(
    .EXPONENT_WIDTH(MUL_EXPONENT_WIDTH),
    .MANTISSA_WIDTH(MUL_MANTISSA_WIDTH)
)
sp_result_gen_inst
(
    .op_a_in    (op_a_eff_fp),
    .op_b_in    (op_b_eff_fp),
    .prod_nan   (prod_nan   ),
    .prod_inf   (prod_inf   ),
    .prod_zero  (prod_zero  ),
    .op_a_denorm(op_a_denorm),
    .op_b_denorm(op_b_denorm),
    .prod_sign  (prod_sign  )
);

hsf3_bvd #(
    .EXPONENT_WIDTH(ACC_EXPONENT_WIDTH),
    .MANTISSA_WIDTH(ACC_MANTISSA_WIDTH)
)
bvd_op_c_inst
(
    .op_in    (op_c_eff_fp),
    .is_nan   (op_c_nan   ),
    .is_inf   (op_c_inf   ),
    .is_denorm(op_c_denorm),
    .is_zero  (op_c_zero  )
);

hsf3_fma_sp_result_gen #(
    .EXPONENT_WIDTH(ACC_EXPONENT_WIDTH),
    .MANTISSA_WIDTH(ACC_MANTISSA_WIDTH),
    .FP_ROUND_MODE (FP_ROUND_MODE     )
)
fma_sp_result_gen_inst
(
    .prod_nan   (prod_nan          ),
    .prod_inf   (prod_inf          ),
    .prod_zero  (prod_zero         ),
    .prod_sign  (prod_sign         ),
    .op_c_in    (op_c_eff_fp       ),
    .c_nan      (op_c_nan          ),
    .c_inf      (op_c_inf          ),
    .c_zero     (op_c_zero         ),
    .result_pass(result_pass       ),
    .pass_result(pass_result       ),
    .pass_inf   (flags_out.pass_inf),
    .pass_nan   (flags_out.pass_nan)
);

// A zero exponent field has no hidden bit, including for signed zero.
assign ext_mant_a            = {|op_a_eff_fp.exp, op_a_eff_fp.mantissa};
assign ext_mant_b            = {|op_b_eff_fp.exp, op_b_eff_fp.mantissa};
assign ext_mant_c            = {|op_c_eff_fp.exp, op_c_eff_fp.mantissa};

`GENERATE_START
if (EN_DAZ_MODE == BOOL_FALSE) begin : g_precision_mode_lzc
    // Leading zero counter for de-normalized numbers
    hsf3_hblzc #(
        .DATA_WIDTH     ($bits(mul_ext_mant_t)),
        .LZC_BLOCK_WIDTH(4                    )
    )
    lzc_mant_a_inst
    (
        .din(ext_mant_a),
        .lzc(lzc_mant_a)
    );

    hsf3_hblzc #(
        .DATA_WIDTH     ($bits(mul_ext_mant_t)),
        .LZC_BLOCK_WIDTH(4                    )
    )
    lzc_mant_b_inst
    (
        .din(ext_mant_b),
        .lzc(lzc_mant_b)
    );

    hsf3_hblzc #(
        .DATA_WIDTH     ($bits(acc_ext_mant_t)),
        .LZC_BLOCK_WIDTH(4                    )
    )
    lzc_mant_c_inst
    (
        .din(ext_mant_c),
        .lzc(lzc_mant_c)
    );
end : g_precision_mode_lzc
else begin : g_daz_mode_lzc
    assign lzc_mant_a  = '0;
    assign lzc_mant_b  = '0;
    assign lzc_mant_c  = '0;
end : g_daz_mode_lzc
`GENERATE_END

// On a bypass, mux pass_result onto the C outputs and clear C shift/denorm controls.
assign ext_mant_a_out        = ext_mant_a;
assign ext_mant_b_out        = ext_mant_b;
assign ext_mant_c_out        = result_pass ? {1'b0, pass_result.mantissa} : ext_mant_c;

assign exp_a_out             = op_a_eff_fp.exp;
assign exp_b_out             = op_b_eff_fp.exp;
assign exp_c_out             = result_pass ? pass_result.exp : op_c_eff_fp.exp;

assign lzc_a_out             = lzc_mant_a;
assign lzc_b_out             = lzc_mant_b;
assign lzc_c_out             = result_pass ? '0 : lzc_mant_c;

assign flags_out.prod_sign   = prod_sign;
assign flags_out.c_sign      = result_pass ? pass_result.sign : op_c_eff_fp.sign;
assign flags_out.c_zero      = op_c_zero;
assign flags_out.result_pass = result_pass;
assign flags_out.op_a_denorm = op_a_denorm;
assign flags_out.op_b_denorm = op_b_denorm;
assign flags_out.op_c_denorm = !result_pass && op_c_denorm;

// For linter: avoid unused bits
assign _unused_ok            = &{1'b0, op_a_eff_fp.sign, op_b_eff_fp.sign};

endmodule : hsf3_preproc_s1
