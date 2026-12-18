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
// RELEASE VERSION: 0.3
// VERSION DESCRIPTION: Add mixed-precision datapath width helper functions
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2025/11/23    First Edition
// 0.2        O. Tsusaki    2026/12/09    Fix some lint problems
// 0.3        O. Tsusaki    2026/12/18    Add shared datapath width functions for
//                                        mixed-precision FMA
//-------------------------------------------------------------------------
// PURPOSE: Type definitions for pipelined floating point fused multiply-adder (FMA)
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

    // -------------------------------------------------------------------------
    // Mixed-precision datapath width helpers
    // -------------------------------------------------------------------------

    // Packed operand width: 1 sign bit + exponent + mantissa
    function automatic int hsf3_op_width(input int exp_w, input int mant_w);
        return 1 + exp_w + mant_w;
    endfunction : hsf3_op_width

    // Leading-zero count width for a (mant_w + 1)-bit extended mantissa (range 0..mant_w+1)
    // Uses a bounded loop instead of $clog2(arg) for Synopsys DC Presto compatibility.
    function automatic int hsf3_lzc_width(input int mant_w);
        int val;
        int bits;
        val  = mant_w + 1;
        bits = 0;
        for (int i = 0; i < 31; i++) begin
            if (val > 0) begin
                bits = bits + 1;
                val  = val >> 1;
            end
        end
        return bits;
    endfunction : hsf3_lzc_width

    // Signed real-exponent width for one format (covers biased exp and subnormal 1 - lzc)
    function automatic int hsf3_rexp_width(input int exp_w, input int mant_w);
        int lzc_w;
        lzc_w = hsf3_lzc_width(mant_w);
        return ((exp_w > lzc_w) ? exp_w : lzc_w) + 1;
    endfunction : hsf3_rexp_width

    // Signed exponent sum width shared from Preproc through RndPack
    function automatic int hsf3_rexp_sum_width(
            input int mul_exp_w, input int mul_mant_w,
            input int acc_exp_w, input int acc_mant_w);
        int mul_rexp_w;
        int acc_rexp_w;
        mul_rexp_w = hsf3_rexp_width(mul_exp_w, mul_mant_w);
        acc_rexp_w = hsf3_rexp_width(acc_exp_w, acc_mant_w);
        return ((mul_rexp_w > acc_rexp_w) ? mul_rexp_w : acc_rexp_w) + 2;
    endfunction : hsf3_rexp_sum_width

    // Raw product mantissa width: (mul_mant_w + 1) x (mul_mant_w + 1)
    function automatic int hsf3_full_prod_width(input int mul_mant_w);
        return mul_mant_w * 2 + 2;
    endfunction : hsf3_full_prod_width

    // Lower adder width: wide enough for both full product and ACC GRS/sticky/bypass room
    function automatic int hsf3_add_low_width(input int mul_mant_w, input int acc_mant_w);
        int full_prod_w;
        int min_acc_low_w;
        full_prod_w   = hsf3_full_prod_width(mul_mant_w);
        min_acc_low_w = acc_mant_w + 4;
        return (full_prod_w > min_acc_low_w) ? full_prod_w : min_acc_low_w;
    endfunction : hsf3_add_low_width

    // Trailing zeros padded below the product when full_prod_w < acc_mant_w + 4
    function automatic int hsf3_prod_guard_pad(input int mul_mant_w, input int acc_mant_w);
        return hsf3_add_low_width(mul_mant_w, acc_mant_w) - hsf3_full_prod_width(mul_mant_w);
    endfunction : hsf3_prod_guard_pad

    // Upper adder width above the product (holds unshifted C + borrow/guard room for ACC)
    function automatic int hsf3_add_high_width(input int acc_mant_w);
        return acc_mant_w + 3;
    endfunction : hsf3_add_high_width

    // Aligned C width (excluding the trailing sticky bit)
    function automatic int hsf3_aligned_width(input int mul_mant_w, input int acc_mant_w);
        return hsf3_add_low_width(mul_mant_w, acc_mant_w) + hsf3_add_high_width(acc_mant_w);
    endfunction : hsf3_aligned_width

    // Full mantissa sum width (aligned width + trailing c_sft_sticky bit)
    function automatic int hsf3_sum_width(input int mul_mant_w, input int acc_mant_w);
        return hsf3_aligned_width(mul_mant_w, acc_mant_w) + 1;
    endfunction : hsf3_sum_width
endpackage : hsf3_typedef_pkg
