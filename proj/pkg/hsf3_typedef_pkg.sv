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
// FILE NAME: hsf3_typedef_pkg.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.2
// VERSION DESCRIPTION: Fix some lint problems
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2025/11/23    First Edition
// 0.2        O. Tsusaki    2026/12/09    Fix some lint problems
//-------------------------------------------------------------------------
// PURPOSE: Type definitions for pipelined floating point fused multipy-adder (FMA)
//
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Type definitions for pipelined floating point FMA
package hsf3_typedef_pkg;
    typedef enum
    {
        FP_ROUND_MODE_TIES_TO_EVEN,
        FP_ROUND_MODE_TOWARD_ZERO,
        FP_ROUND_MODE_TOWARD_POSITIVE,
        FP_ROUND_MODE_TOWARD_NEGATIVE
    } fp_round_mode_e;

    typedef struct packed
    {
        logic guard;
        logic round;
        logic sticky;
    } grs_s;

    typedef struct packed
    {
        logic prod_sign;
        logic c_sign;
        logic c_zero;
        logic result_pass;
        logic pass_nan;
        logic pass_inf;

        logic op_a_denorm;
        logic op_b_denorm;
        logic op_c_denorm;
    } preproc_s1_flags_s;

    typedef struct packed
    {
        logic prod_sign;
        logic c_sign;
        logic c_zero;
        logic result_pass;
        logic pass_nan;
        logic pass_inf;
    } preproc_flags_s;

    typedef struct packed
    {
        logic prod_sign;
        logic c_sign;
        logic add_sub;
        logic result_pass;
        logic pass_nan;
        logic pass_inf;
    } malu_s1_flags_s;

    typedef struct packed
    {
        logic prod_sign;
        logic c_sign;
        logic add_sub;
        logic result_pass;
        logic pass_nan;
        logic pass_inf;

        logic c_sft_sticky;
    } malu_flags_s;

    typedef struct packed
    {
        logic result_sign;
        logic result_pass;
        logic pass_nan;
        logic pass_inf;

        logic add_sub;
        logic c_has_carry_low;
        logic mant_is_neg;
    } aalu_s1_flags_s;

    typedef struct packed
    {
        logic result_sign;
        logic result_pass;
        logic pass_nan;
        logic pass_inf;
    } aalu_flags_s;

    typedef struct packed
    {
        logic result_sign;
        logic exact_zero;
        logic result_pass;
        logic pass_nan;
        logic pass_inf;
    } renorm_flags_s;

    typedef struct packed
    {
        logic result_sign;
        logic result_pass;
        logic pass_nan;
        logic pass_inf;
        logic window_empty;
    } renorm_s1_flags_s;

    typedef struct packed
    {
        logic is_nan;
        logic is_inf;
    } exception_flags_s;

    localparam int RENORM_FINE_OFF_W = 3;

    // 2-bit for guard and round, and extra 2^N-bit for maximum offset in group
    localparam int RENORM_WIN_EXT_BITS = 2 + (1 << RENORM_FINE_OFF_W) - 1;

    typedef logic [RENORM_FINE_OFF_W - 1:0] renorm_fine_off_t;
endpackage : hsf3_typedef_pkg
