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
// FILE NAME: hsf3_cadder.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 1.0
// VERSION DESCRIPTION: Re-design for new aligned operand C and product lower bits
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2026/11/24    First Edition cloned from HSF1
// 1.0        O. Tsusaki    2026/12/13    Re-design for new aligned operand C
//                                        and product lower bits
//-------------------------------------------------------------------------
// PURPOSE: Core adder for mantissas in floating point adder
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE       DESCRIPTION                 DEFAULT VALUE
// DATA_WIDTH          1-1024      Operand data bit width      24
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Core adder for mantissas in floating point adder
module hsf3_cadder
#(
    parameter int DATA_WIDTH = 24
)
(
    input  logic [DATA_WIDTH - 1:0]     op_a_in,
    input  logic [DATA_WIDTH - 1:0]     op_b_in,
    input  logic                        carry_in,
    input  logic                        invert_a,

    output logic [DATA_WIDTH -1:0]      result_out,
    output logic                        carry_out
);

typedef logic [DATA_WIDTH + 1 - 1:0] adder_op_t;

// Invert either operand and add one to form its two's complement.
adder_op_t adder_op_a;
adder_op_t adder_op_b;
adder_op_t adder_cin;

assign adder_op_a              = {1'b0, invert_a ? ~op_a_in : op_a_in};
assign adder_op_b              = {1'b0, op_b_in};
assign adder_cin               = {{DATA_WIDTH{1'b0}}, carry_in};

assign {carry_out, result_out} = adder_op_a + adder_op_b + adder_cin;

endmodule : hsf3_cadder
