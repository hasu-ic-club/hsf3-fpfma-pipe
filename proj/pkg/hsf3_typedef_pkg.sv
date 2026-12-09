//+FHDR--------------------------------------------------------------------
// Copyright (C) 2026 Hasunosora IC Design Club
// MIT License
// Permission is hereby granted, free of charge, to any person obtaining a
// copy of this design and associated documentation files (the “Design”),
// to deal in the Design without restriction, including without limitation
// the rights to use, copy, modify, merge, publish, distribute, sublicense,
// and/or sell copies of the Design, and to permit persons to whom the
// Design is furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included
// in all copies or substantial portions of the Design.
//
// THE DESIGN IS PROVIDED “AS IS”, WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
// MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
// IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
// DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
// TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
// DESIGN OR THE USE OR OTHER DEALINGS IN THE DESIGN.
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
    } preproc_flags_s;

    typedef struct packed
    {
        logic prod_sign;
        logic c_sign;
        logic add_sub;
        logic result_pass;
    } malu_flags_s;

    typedef struct packed
    {
        logic result_sign;
        logic exact_zero;
        logic result_pass;
    } aalu_flags_s;

    typedef struct packed
    {
        logic result_sign;
        logic exact_zero;
        logic result_pass;
    } renorm_flags_s;

    typedef struct packed
    {
        logic is_nan;
        logic is_inf;
    } exception_flags_s;

    localparam int RENORM_FINE_OFFSET_WIDTH = 3;

    // 2-bit for guard and round, and extra 2^N-bit for maximum offset in group
    localparam int RENORM_WINDOW_EXTRA_BITS = 2 + (1 << RENORM_FINE_OFFSET_WIDTH) - 1;

    typedef logic [RENORM_FINE_OFFSET_WIDTH - 1:0] renorm_fine_off_t;
endpackage : hsf3_typedef_pkg
