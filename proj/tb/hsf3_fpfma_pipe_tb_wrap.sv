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
// FILE NAME: hsf3_fpfma_pipe_tb_wrap.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.5
// VERSION DESCRIPTION: Support independent MUL/ACC mixed precision
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2026/11/24    Initial version
// 0.2        O. Tsusaki    2026/12/9     Add EN_LAST_CTRL_PIPE parameter
// 0.3        O. Tsusaki    2026/12/13    Add EN_DAZ_FTZ_MODE parameter
// 0.4        O. Tsusaki    2026/12/15    Add LATENCY and MANUAL_SLICE parameters
//                                        and export tb_manual_slice inspection port
// 0.5        O. Tsusaki    2026/12/18    Replace EXPONENT_WIDTH/MANTISSA_WIDTH with
//                                        independent MUL_* and ACC_* width parameters
//-------------------------------------------------------------------------
// PURPOSE: Cocotb testbench DUV wrapper for HSF3
//          Converts integer FP_ROUND_MODE into the enum type for simulators
//          that cannot override enum parameters directly.
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE           DESCRIPTION                    DEFAULT VALUE
// MUL_EXPONENT_WIDTH  1-32            Multiplier (A/B) exp width     8
// MUL_MANTISSA_WIDTH  1-128           Multiplier (A/B) mant width    23
// ACC_EXPONENT_WIDTH  1-32            Accumulator (C/out) exp width  8
// ACC_MANTISSA_WIDTH  1-128           Accumulator (C/out) mant width 23
// FP_ROUND_MODE       fp_round_mode_e Floating point rounding        FP_ROUND_MODE_TIES_TO_EVEN
//                                     mode
// EN_LAST_CTRL_PIPE   int             Enable last control            0
//                                     pipeline registers
// EN_DAZ_FTZ_MODE     int             Enable DAZ/FTZ mode            0
// LATENCY             5-10            Pipeline latency               5
// MANUAL_SLICE        0-31            Manual 5-bit slice mask        0
//                                     (0 = automatic slicing)
//
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hsf3_macros.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Cocotb testbench DUV wrapper for HSF3
module hsf3_fpfma_pipe_tb_wrap
import hs_ifr_misc_typedefs_pkg::*;
import hsf3_typedef_pkg::*;
#(
    parameter int MUL_EXPONENT_WIDTH = 8,
    parameter int MUL_MANTISSA_WIDTH = 23,
    parameter int ACC_EXPONENT_WIDTH = 8,
    parameter int ACC_MANTISSA_WIDTH = 23,
    parameter int FP_ROUND_MODE      = 0,
    parameter int EN_LAST_CTRL_PIPE  = 0,
    parameter int EN_DAZ_FTZ_MODE    = 0,
    parameter int LATENCY            = 5,
    parameter int MANUAL_SLICE       = 0,
    `LP_MODULE int MUL_OP_WIDTH = hsf3_op_width(MUL_EXPONENT_WIDTH, MUL_MANTISSA_WIDTH),
    `LP_MODULE int ACC_OP_WIDTH = hsf3_op_width(ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH)
)
(
    // Clock & reset
    input  logic                      clk,
    input  logic                      aresetn,

    // Operators input (handshake)
    input  logic [MUL_OP_WIDTH - 1:0] op_a_in,
    input  logic [MUL_OP_WIDTH - 1:0] op_b_in,
    input  logic [ACC_OP_WIDTH - 1:0] op_c_in,
    input  logic                      op_valid,
    output logic                      op_ready,

    // Result output (handshake)
    output logic [ACC_OP_WIDTH - 1:0] result_out,
    output logic                      result_valid,
    input  logic                      result_ready,

    // Exception output (sync with result)
    output logic                      exception_out,       // Indicate the result has exception value (NaN/infinite)
    output logic                      nan_out,             // Indicate the result is NaN
    output logic                      inf_out,             // Indicate the result is infinite

    // Following signals are for debug/testbench inspection only
    output logic [31:0]               tb_mul_exponent_width,
    output logic [31:0]               tb_mul_mantissa_width,
    output logic [31:0]               tb_acc_exponent_width,
    output logic [31:0]               tb_acc_mantissa_width,
    output logic [31:0]               tb_fp_round_mode,
    output logic [31:0]               tb_en_last_ctrl_pipe,
    output logic [31:0]               tb_en_daz_ftz_mode,
    output logic [31:0]               tb_pipeline_latency,
    output logic [31:0]               tb_manual_slice
);

hsf3_fpfma_pipe #(
    .MUL_EXPONENT_WIDTH(MUL_EXPONENT_WIDTH             ),
    .MUL_MANTISSA_WIDTH(MUL_MANTISSA_WIDTH             ),
    .ACC_EXPONENT_WIDTH(ACC_EXPONENT_WIDTH             ),
    .ACC_MANTISSA_WIDTH(ACC_MANTISSA_WIDTH             ),
    .FP_ROUND_MODE     (fp_round_mode_e'(FP_ROUND_MODE)),
    .EN_LAST_CTRL_PIPE (bool_e'(EN_LAST_CTRL_PIPE)     ),
    .EN_DAZ_FTZ_MODE   (bool_e'(EN_DAZ_FTZ_MODE)       ),
    .LATENCY           (LATENCY                        ),
    .MANUAL_SLICE      (5'(MANUAL_SLICE)               )
)
duv
(
    .clk          (clk          ),
    .aresetn      (aresetn      ),
    .op_a_in      (op_a_in      ),
    .op_b_in      (op_b_in      ),
    .op_c_in      (op_c_in      ),
    .op_valid     (op_valid     ),
    .op_ready     (op_ready     ),
    .result_out   (result_out   ),
    .result_valid (result_valid ),
    .result_ready (result_ready ),
    .exception_out(exception_out),
    .nan_out      (nan_out      ),
    .inf_out      (inf_out      )
);

assign tb_mul_exponent_width = 32'(MUL_EXPONENT_WIDTH);
assign tb_mul_mantissa_width = 32'(MUL_MANTISSA_WIDTH);
assign tb_acc_exponent_width = 32'(ACC_EXPONENT_WIDTH);
assign tb_acc_mantissa_width = 32'(ACC_MANTISSA_WIDTH);
assign tb_fp_round_mode      = 32'(FP_ROUND_MODE);
assign tb_en_last_ctrl_pipe  = 32'(EN_LAST_CTRL_PIPE);
assign tb_en_daz_ftz_mode    = 32'(EN_DAZ_FTZ_MODE);
assign tb_pipeline_latency   = 32'(LATENCY);
assign tb_manual_slice       = 32'(MANUAL_SLICE);

endmodule : hsf3_fpfma_pipe_tb_wrap
