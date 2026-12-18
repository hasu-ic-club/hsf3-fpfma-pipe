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
// FILE NAME: hsf3_macros.svh
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.2
// VERSION DESCRIPTION: Support named typedefs for mixed-precision FMA
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2026/11/23    First Edition
// 0.2        O. Tsusaki    2026/12/18    Add named typedef variants for mixed
//                                        MUL/ACC precision scopes
//-------------------------------------------------------------------------
// PURPOSE: Macros for F3 floating point FMA
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE       DESCRIPTION                 DEFAULT VALUE
// N/A
//-FHDR--------------------------------------------------------------------

`ifndef HSF3_MACROS_SVH
`define HSF3_MACROS_SVH

`define HSF3_MANTISSA_TYPEDEF_NAMED(TYPE_NAME, MANT_BW) \
    typedef logic [MANT_BW - 1:0] TYPE_NAME
`define HSF3_EXPONENT_TYPEDEF_NAMED(TYPE_NAME, EXP_BW) \
    typedef logic [EXP_BW - 1:0] TYPE_NAME
`define HSF3_EXT_MANT_TYPEDEF_NAMED(TYPE_NAME, MANT_BW) \
    typedef logic [MANT_BW + 1 - 1:0] TYPE_NAME
`define HSF3_PROD_MANT_TYPEDEF_NAMED(TYPE_NAME, MANT_BW) \
    typedef logic [MANT_BW * 2 + 2 - 1:0] TYPE_NAME
`define HSF3_FP_TYPEDEF_NAMED(TYPE_NAME, EXP_BW, MANT_BW) typedef struct packed \
{ \
    logic sign; \
    logic [EXP_BW  - 1:0] exp; \
    logic [MANT_BW - 1:0] mantissa; \
} TYPE_NAME

`define HSF3_MANTISSA_TYPEDEF(MANT_BW) `HSF3_MANTISSA_TYPEDEF_NAMED(fp_mant_t, MANT_BW)
`define HSF3_EXPONENT_TYPEDEF(EXP_BW) `HSF3_EXPONENT_TYPEDEF_NAMED(fp_exp_t, EXP_BW)
`define HSF3_EXT_MANT_TYPEDEF(MANT_BW) `HSF3_EXT_MANT_TYPEDEF_NAMED(fp_ext_mant_t, MANT_BW)
`define HSF3_PROD_MANT_TYPEDEF(MANT_BW) `HSF3_PROD_MANT_TYPEDEF_NAMED(fp_prod_mant_t, MANT_BW)
`define HSF3_FP_TYPEDEF(EXP_BW, MANT_BW) `HSF3_FP_TYPEDEF_NAMED(fp_s, EXP_BW, MANT_BW)

`endif // HSF3_MACROS_SVH
