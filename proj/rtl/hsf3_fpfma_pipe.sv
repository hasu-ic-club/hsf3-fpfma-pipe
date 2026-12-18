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
// FILE NAME: hsf3_fpfma_pipe.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.7
// VERSION DESCRIPTION: Support independent MUL/ACC mixed precision
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2026/11/23    First Edition
// 0.2        O. Tsusaki    2026/11/24    Multiplier Pipeline Optimized Edition
// 0.3        O. Tsusaki    2026/12/07    Add a option in parameter to enable
//                                        user to enable control signal registers
//                                        in last stage pipeline to improve
//                                        the timing in long cascade chain.
// 0.4        O. Tsusaki    2026/12/13    Apply architecture optimization.
//                                        - Use single shifter for operand C
//                                          instead of double shifter on both C
//                                          and product.
//                                        - Pre-align operand C in MALU stage
//                                          with multiply simultaneously to reduce
//                                          the timing pressure in AALU stage.
//                                        - Replace the C right shifter by a new
//                                          narrow input jam shifter to reduce
//                                          area and increase fMax.
//                                        - Use double adder to calculate
//                                          add/subtract simultaneously to get
//                                          minimized logic path. Also, same logic
//                                          of adders can be merged by advanced
//                                          synthesis tools.
// 0.5        O. Tsusaki    2026/12/13    Add DAZ/FTZ mode option (EN_DAZ_FTZ_MODE).
// 0.6        O. Tsusaki    2026/12/15    Add configurable 5-10 stage variable
//                                        pipelining (LATENCY / MANUAL_SLICE).
// 0.7        O. Tsusaki    2026/12/18    Support independent MUL (A/B) and ACC
//                                        (C/result) floating-point precision widths,
//                                        plus zero-padded low-bit adder optimization
//                                        in AALU when PROD_GUARD_PAD > 0.
//-------------------------------------------------------------------------
// PURPOSE: Pipelined floating-point fused multiply-adder (FMA)
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE           DESCRIPTION                    DEFAULT VALUE
// MUL_EXPONENT_WIDTH  1-32            Multiplier (A/B) exp width     8
// MUL_MANTISSA_WIDTH  1-128           Multiplier (A/B) mant width    23
// ACC_EXPONENT_WIDTH  1-32            Accumulator (C/out) exp width  8
// ACC_MANTISSA_WIDTH  1-128           Accumulator (C/out) mant width 23
// FP_ROUND_MODE       fp_round_mode_e Floating point rounding        FP_ROUND_MODE_TIES_TO_EVEN
//                                     mode
// EN_LAST_CTRL_PIPE   BOOL_FALSE/     Enable or disable the control  BOOL_FALSE
//                     BOOL_TRUE       (handshake) signal register
//                                     in last stage of pipeline.
//                                     This increases the area but
//                                     breaks the path of the READY
//                                     signal, improves the timing
//                                     of cascaded modules.
// EN_DAZ_FTZ_MODE     BOOL_FALSE/     Enable DAZ/FTZ mode            BOOL_FALSE
//                     BOOL_TRUE
// LATENCY             5..10           Latency of the pipeline        5
// MANUAL_SLICE        bit [4:0]       Set bit to enable corresp-     5'b00000
//                                     onding pipeline slice
//                                     Set to all zero makes slice
//                                     control automaticlly.
//                                     The pipeline is from LSB to
//                                     MSB:
//                                     [0]: Preproc: S1, S2
//                                     [1]: MALU: S1, S2
//                                     [2]: AALU: S1, S2
//                                     [3]: Renorm: S1, S2
//                                     [4]: RndPack: S1, S2
//                                     Note: Count of 1 in this option
//                                     must matching LATENCY - 5
//
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hsf3_macros.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Pipelined floating-point fused multiply-adder (FMA)
module hsf3_fpfma_pipe
import hs_ifr_misc_typedefs_pkg::*;
import hs_math_basic_pkg::hamming_dist;
import hsf3_typedef_pkg::*;
#(
    parameter int             MUL_EXPONENT_WIDTH = 8,
    parameter int             MUL_MANTISSA_WIDTH = 23,
    parameter int             ACC_EXPONENT_WIDTH = 8,
    parameter int             ACC_MANTISSA_WIDTH = 23,
    parameter fp_round_mode_e FP_ROUND_MODE      = FP_ROUND_MODE_TIES_TO_EVEN,
    parameter bool_e          EN_LAST_CTRL_PIPE  = BOOL_FALSE,
    parameter bool_e          EN_DAZ_FTZ_MODE    = BOOL_FALSE,
    parameter int             LATENCY            = 5,
    parameter bit [4:0]       MANUAL_SLICE       = 5'b00000,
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
    output logic                      exception_out,    // Indicate the result has exception value (NaN/infinite)
    output logic                      nan_out,          // Indicate the result is NaN
    output logic                      inf_out           // Indicate the result is infinite
);

// Function to get slice enable automatically
function automatic bit [4:0] resolve_slice_en(
        input int latency, input bit [4:0] en_slice);
    if (en_slice != '0) begin
        return en_slice;
    end
    else if ((latency > 5) && (latency <= 10)) begin
        case (latency)
            6: return 5'b00010;  // Latency = 6 (MALU)
            7: return 5'b01010;  // Latency = 7 (MALU, Renorm)
            8: return 5'b01110;  // Latency = 8 (MALU, AALU, Renorm)
            9: return 5'b01111;  // Latency = 9 (Preproc, MALU, AALU, Renorm)
            10: return 5'b11111; // Latency = 10 (Preproc, MALU, AALU, Renorm, RndPack)
            default: return 5'b0;
        endcase
    end
    else begin
        return 5'b0;
    end
endfunction : resolve_slice_en

// Set slice enable manually or automatically
localparam bit [4:0]     SLICE_EN                 = resolve_slice_en(LATENCY, MANUAL_SLICE);

// Assert the latency is in range
`GENERATE_START
if ((LATENCY < 5) || (LATENCY > 10)) begin : g_lat_oor
    initial $fatal(1, "Latency must be between in 5 and 10, got %0d", LATENCY);
end : g_lat_oor
`GENERATE_END

// Assert the slice control is valid and map the slice
`GENERATE_START
if (MANUAL_SLICE == '0) begin : g_slice_auto
`ifndef SYNTHESIS
    initial $info("hsf3_fpfma_pipe use automatic pipeline slicing for latency %0d", LATENCY);
`endif
end : g_slice_auto
else begin : g_slice_manual
    localparam int SLICE_ONES     = hamming_dist(64'(MANUAL_SLICE), 64'(5'b00000));
    if (SLICE_ONES != (LATENCY - 5)) begin : g_slice_invalid
        initial $fatal(1, "Counts of 1 in MANUAL_SLICE must matching LATENCY - 5 (%0d), got %0d",
                LATENCY - 5, SLICE_ONES);
    end : g_slice_invalid
end : g_slice_manual
`GENERATE_END

`HSF3_EXT_MANT_TYPEDEF_NAMED(mul_ext_mant_t, MUL_MANTISSA_WIDTH);
`HSF3_EXT_MANT_TYPEDEF_NAMED(acc_ext_mant_t, ACC_MANTISSA_WIDTH);
`HSF3_PROD_MANT_TYPEDEF(MUL_MANTISSA_WIDTH);

localparam int           NUM_STAGES               = LATENCY;
localparam int           NUM_STAGE_EXCEPT_SKID    = NUM_STAGES - 1;

localparam int           MUL_LZC_WIDTH            = hsf3_lzc_width(MUL_MANTISSA_WIDTH);
localparam int           ACC_LZC_WIDTH            = hsf3_lzc_width(ACC_MANTISSA_WIDTH);
localparam int           REXP_ACC_WIDTH           = hsf3_rexp_width(ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH);
localparam int           REXP_SUM_WIDTH           = hsf3_rexp_sum_width(
        MUL_EXPONENT_WIDTH, MUL_MANTISSA_WIDTH, ACC_EXPONENT_WIDTH, ACC_MANTISSA_WIDTH);
localparam int           ADD_LOW_WIDTH            = hsf3_add_low_width(MUL_MANTISSA_WIDTH, ACC_MANTISSA_WIDTH);
localparam int           ADD_HIGH_WIDTH           = hsf3_add_high_width(ACC_MANTISSA_WIDTH);
localparam int           ALIGNED_WIDTH            = hsf3_aligned_width(MUL_MANTISSA_WIDTH, ACC_MANTISSA_WIDTH);
localparam int           SUM_LOW_WIDTH            = ADD_LOW_WIDTH + 1;
localparam int           SUM_WIDTH                = hsf3_sum_width(MUL_MANTISSA_WIDTH, ACC_MANTISSA_WIDTH);
localparam int           C_SHIFT_WIDTH            = ALIGNED_WIDTH + 1;
localparam int           C_SFT_AMT_WIDTH          = $clog2(C_SHIFT_WIDTH + 1);

localparam int           GROUP_SIZE               = 1 << RENORM_FINE_OFF_W;
localparam int           PAD_LOW                  = ACC_MANTISSA_WIDTH + 2;
localparam int           VALID_WINDOW_COUNT       = (EN_DAZ_FTZ_MODE == BOOL_TRUE) ? SUM_WIDTH : (SUM_WIDTH + PAD_LOW);
localparam int           GROUP_COUNT              = (VALID_WINDOW_COUNT + GROUP_SIZE - 1) / GROUP_SIZE;
// The bank size is a power of two so the group index can be split into two fields.
localparam int           CANDIDATE_PER_BANK       = 4;
localparam int           CANDIDATE_IDX_WIDTH      = $clog2(CANDIDATE_PER_BANK);
localparam int           GROUP_IDX_WIDTH          = (GROUP_COUNT > CANDIDATE_PER_BANK) ? $clog2(GROUP_COUNT) : CANDIDATE_IDX_WIDTH;
localparam int           LEAD_IDX_WIDTH           = $clog2(SUM_WIDTH + 1) + 1;

typedef logic signed [REXP_ACC_WIDTH - 1:0]  acc_rexp_t;
typedef logic        [C_SFT_AMT_WIDTH - 1:0] c_sft_amt_t;
typedef logic signed [REXP_SUM_WIDTH - 1:0]  prod_rexp_t;
typedef logic        [SUM_WIDTH - 1:0]       mant_sum_t;
typedef logic        [ALIGNED_WIDTH - 1:0]   c_aligned_t;

// Packed structures for inter-stage data path
typedef struct packed
{
    mul_ext_mant_t                   ext_mant_a;
    mul_ext_mant_t                   ext_mant_b;
    acc_ext_mant_t                   ext_mant_c;
    logic [MUL_EXPONENT_WIDTH - 1:0] exp_a;
    logic [MUL_EXPONENT_WIDTH - 1:0] exp_b;
    logic [ACC_EXPONENT_WIDTH - 1:0] exp_c;
    logic [MUL_LZC_WIDTH - 1:0]      lzc_a;
    logic [MUL_LZC_WIDTH - 1:0]      lzc_b;
    logic [ACC_LZC_WIDTH - 1:0]      lzc_c;
    preproc_s1_flags_s               flags;
} preproc_s1_s2_dp_s;

typedef struct packed
{
    mul_ext_mant_t  mant_a;
    mul_ext_mant_t  mant_b;
    acc_ext_mant_t  mant_c;
    prod_rexp_t     prod_exp;
    acc_rexp_t      c_exp_or_pass;
    preproc_flags_s flags;
} preproc_malu_dp_s;

typedef struct packed
{
    mul_ext_mant_t  mant_a;
    mul_ext_mant_t  mant_b;
    acc_ext_mant_t  mant_c;
    c_sft_amt_t     c_sft_amt;
    prod_rexp_t     exp_base;
    malu_s1_flags_s flags;
} malu_s1_s2_dp_s;

typedef struct packed
{
    fp_prod_mant_t mant_prod;
    c_aligned_t    c_aligned;
    prod_rexp_t    exp_base;
    malu_flags_s   flags;
} malu_aalu_dp_s;

typedef struct packed
{
    logic [SUM_LOW_WIDTH - 1:0]  mant_sum_low;
    logic [ADD_HIGH_WIDTH - 1:0] c_eff_high;
    prod_rexp_t                  exp_base;
    aalu_s1_flags_s              flags;
} aalu_s1_s2_dp_s;

typedef struct packed
{
    mant_sum_t   mant_sum;
    prod_rexp_t  exp_base;
    aalu_flags_s flags;
} aalu_renorm_dp_s;


typedef struct packed
{
    logic [SUM_WIDTH - 1:0]             mant_sum;
    logic signed [REXP_SUM_WIDTH - 1:0] exp_base;
    logic [GROUP_IDX_WIDTH - 1:0]       group_sel;
    renorm_fine_off_t                   fine_offset;
    logic signed [LEAD_IDX_WIDTH - 1:0] lead_hi;
    renorm_s1_flags_s                   flags;
} renorm_s1_s2_dp_s;

typedef struct packed
{
    logic [$bits(acc_ext_mant_t) + RENORM_WIN_EXT_BITS - 1:0] coarse_window;
    renorm_fine_off_t                                         fine_offset;
    logic                                                     coarse_sticky;
    prod_rexp_t                                               exp_rnd;
    renorm_flags_s                                            flags;
} renorm_rnd_pack_dp_s;

typedef struct packed
{
    acc_ext_mant_t mant_pre_rnd;
    grs_s          grs;
    prod_rexp_t    exp_rnd;
    renorm_flags_s flags;
} rnd_pack_s1_s2_dp_s;

typedef struct packed
{
    logic [ACC_OP_WIDTH - 1:0] result;
    exception_flags_s          exception_flags;
} rnd_pack_out_dp_s;

// Pipeline global enable
logic                    pipe_en;

// Inter-stage handshake
logic                    out_skid_valid;
logic                    out_skid_ready;

// Inter-stage data path
preproc_s1_s2_dp_s       preproc_s1_out;
preproc_s1_s2_dp_s       preproc_s2_in;

preproc_malu_dp_s        preproc_out;
preproc_malu_dp_s        malu_in;

malu_s1_s2_dp_s          malu_s1_out;
malu_s1_s2_dp_s          malu_s2_in;

malu_aalu_dp_s           malu_out;
malu_aalu_dp_s           aalu_in;

aalu_s1_s2_dp_s          aalu_s1_out;
aalu_s1_s2_dp_s          aalu_s2_in;

aalu_renorm_dp_s         aalu_out;
aalu_renorm_dp_s         renorm_in;

renorm_s1_s2_dp_s        renorm_s1_out;
renorm_s1_s2_dp_s        renorm_s2_in;

renorm_rnd_pack_dp_s     renorm_out;
renorm_rnd_pack_dp_s     rnd_pack_in;

rnd_pack_s1_s2_dp_s      rnd_pack_s1_out;
rnd_pack_s1_s2_dp_s      rnd_pack_s2_in;

rnd_pack_out_dp_s        rnd_pack_out;
rnd_pack_out_dp_s        output_dp;

// Pipeline control
hs_dpath_sfr_ce #(
    .RESET_VALUE(1'b0                 ),
    .LATENCY    (NUM_STAGE_EXCEPT_SKID),
    .DATA_TYPE  (logic                )
)
in_valid_sfr_inst (
    .clk    (clk           ),
    .aresetn(aresetn       ),
    .ce     (pipe_en       ),
    .din    (op_valid      ),
    .dout   (out_skid_valid)
);

assign pipe_en                          = out_skid_ready || !out_skid_valid;
assign op_ready                         = pipe_en;

// Stage I: Operand preprocessing
hsf3_preproc #(
    .MUL_EXPONENT_WIDTH(MUL_EXPONENT_WIDTH),
    .MUL_MANTISSA_WIDTH(MUL_MANTISSA_WIDTH),
    .ACC_EXPONENT_WIDTH(ACC_EXPONENT_WIDTH),
    .ACC_MANTISSA_WIDTH(ACC_MANTISSA_WIDTH),
    .FP_ROUND_MODE     (FP_ROUND_MODE     ),
    .EN_DAZ_MODE       (EN_DAZ_FTZ_MODE   )
)
preproc_inst (
    .op_a_in          (op_a_in                  ),
    .op_b_in          (op_b_in                  ),
    .op_c_in          (op_c_in                  ),

    .s1_ext_mant_a_out(preproc_s1_out.ext_mant_a),
    .s1_ext_mant_b_out(preproc_s1_out.ext_mant_b),
    .s1_ext_mant_c_out(preproc_s1_out.ext_mant_c),
    .s1_exp_a_out     (preproc_s1_out.exp_a     ),
    .s1_exp_b_out     (preproc_s1_out.exp_b     ),
    .s1_exp_c_out     (preproc_s1_out.exp_c     ),
    .s1_lzc_a_out     (preproc_s1_out.lzc_a     ),
    .s1_lzc_b_out     (preproc_s1_out.lzc_b     ),
    .s1_lzc_c_out     (preproc_s1_out.lzc_c     ),
    .s1_flags_out     (preproc_s1_out.flags     ),

    .s2_ext_mant_a_in (preproc_s2_in.ext_mant_a ),
    .s2_ext_mant_b_in (preproc_s2_in.ext_mant_b ),
    .s2_ext_mant_c_in (preproc_s2_in.ext_mant_c ),
    .s2_exp_a_in      (preproc_s2_in.exp_a      ),
    .s2_exp_b_in      (preproc_s2_in.exp_b      ),
    .s2_exp_c_in      (preproc_s2_in.exp_c      ),
    .s2_lzc_a_in      (preproc_s2_in.lzc_a      ),
    .s2_lzc_b_in      (preproc_s2_in.lzc_b      ),
    .s2_lzc_c_in      (preproc_s2_in.lzc_c      ),
    .s2_flags_in      (preproc_s2_in.flags      ),

    .mant_a_out       (preproc_out.mant_a       ),
    .mant_b_out       (preproc_out.mant_b       ),
    .mant_c_out       (preproc_out.mant_c       ),
    .prod_exp_out     (preproc_out.prod_exp     ),
    .c_exp_or_pass_out(preproc_out.c_exp_or_pass),
    .flags_out        (preproc_out.flags        )
);

`GENERATE_START
// Intra-stage slice of Preproc: S1 and S2
if (SLICE_EN[0]) begin : g_slice_preproc_on
    hs_unit_dff_noreset_ce #(
        .DATA_TYPE(preproc_s1_s2_dp_s)
    )
    preproc_s1_s2_pipe_inst
    (
        .clk (clk           ),
        .ce  (pipe_en       ),
        .din (preproc_s1_out),
        .dout(preproc_s2_in )
    );
end : g_slice_preproc_on
else begin : g_slice_preproc_off
    // Connect intra stage signals directly
    assign preproc_s2_in           = preproc_s1_out;
end : g_slice_preproc_off
`GENERATE_END

// Pipeline slice between preproc and MALU
hs_unit_dff_noreset_ce #(
    .DATA_TYPE(preproc_malu_dp_s)
)
preproc_malu_pipe_inst
(
    .clk (clk        ),
    .ce  (pipe_en    ),
    .din (preproc_out),
    .dout(malu_in    )
);

// Stage II: Multiply and compute alignment control
hsf3_malu #(
    .MUL_EXPONENT_WIDTH(MUL_EXPONENT_WIDTH),
    .MUL_MANTISSA_WIDTH(MUL_MANTISSA_WIDTH),
    .ACC_EXPONENT_WIDTH(ACC_EXPONENT_WIDTH),
    .ACC_MANTISSA_WIDTH(ACC_MANTISSA_WIDTH)
)
malu_inst (
    .mant_a_in       (malu_in.mant_a       ),
    .mant_b_in       (malu_in.mant_b       ),
    .mant_c_in       (malu_in.mant_c       ),
    .prod_exp_in     (malu_in.prod_exp     ),
    .c_exp_or_pass_in(malu_in.c_exp_or_pass),
    .flags_in        (malu_in.flags        ),

    .s1_c_sft_amt_out(malu_s1_out.c_sft_amt),
    .s1_mant_a_out   (malu_s1_out.mant_a   ),
    .s1_mant_b_out   (malu_s1_out.mant_b   ),
    .s1_mant_c_out   (malu_s1_out.mant_c   ),
    .s1_exp_base_out (malu_s1_out.exp_base ),
    .s1_flags_out    (malu_s1_out.flags    ),

    .s2_c_sft_amt_in (malu_s2_in.c_sft_amt ),
    .s2_mant_a_in    (malu_s2_in.mant_a    ),
    .s2_mant_b_in    (malu_s2_in.mant_b    ),
    .s2_mant_c_in    (malu_s2_in.mant_c    ),
    .s2_exp_base_in  (malu_s2_in.exp_base  ),
    .s2_flags_in     (malu_s2_in.flags     ),

    .prod_mant_out   (malu_out.mant_prod   ),
    .c_aligned_out   (malu_out.c_aligned   ),
    .exp_base_out    (malu_out.exp_base    ),
    .flags_out       (malu_out.flags       )
);

`GENERATE_START
// Intra-stage slice of MALU: S1 and S2
if (SLICE_EN[1]) begin : g_slice_malu_on
    hs_unit_dff_noreset_ce #(
        .DATA_TYPE(malu_s1_s2_dp_s)
    )
    malu_s1_s2_pipe_inst
    (
        .clk (clk        ),
        .ce  (pipe_en    ),
        .din (malu_s1_out),
        .dout(malu_s2_in )
    );
end : g_slice_malu_on
else begin : g_slice_malu_off
    // Connect intra-stage signals directly
    assign malu_s2_in             = malu_s1_out;
end : g_slice_malu_off
`GENERATE_END

// Pipeline slice between MALU and AALU
hs_unit_dff_noreset_ce #(
    .DATA_TYPE(malu_aalu_dp_s)
)
malu_aalu_pipe_inst
(
    .clk (clk     ),
    .ce  (pipe_en ),
    .din (malu_out),
    .dout(aalu_in )
);

// Stage III: Align operands and add or subtract
hsf3_aalu #(
    .MUL_EXPONENT_WIDTH(MUL_EXPONENT_WIDTH),
    .MUL_MANTISSA_WIDTH(MUL_MANTISSA_WIDTH),
    .ACC_EXPONENT_WIDTH(ACC_EXPONENT_WIDTH),
    .ACC_MANTISSA_WIDTH(ACC_MANTISSA_WIDTH)
)
aalu_inst (
    .prod_mant_in       (aalu_in.mant_prod       ),
    .c_aligned_in       (aalu_in.c_aligned       ),
    .exp_base_in        (aalu_in.exp_base        ),
    .flags_in           (aalu_in.flags           ),

    .s1_mant_sum_low_out(aalu_s1_out.mant_sum_low),
    .s1_c_eff_high_out  (aalu_s1_out.c_eff_high  ),
    .s1_exp_base_out    (aalu_s1_out.exp_base    ),
    .s1_flags_out       (aalu_s1_out.flags       ),

    .s2_mant_sum_low_in (aalu_s2_in.mant_sum_low ),
    .s2_c_eff_high_in   (aalu_s2_in.c_eff_high   ),
    .s2_exp_base_in     (aalu_s2_in.exp_base     ),
    .s2_flags_in        (aalu_s2_in.flags        ),

    .mant_sum_out       (aalu_out.mant_sum       ),
    .exp_base_out       (aalu_out.exp_base       ),
    .flags_out          (aalu_out.flags          )
);

`GENERATE_START
// Intra-stage slice of AALU: S1 and S2
if (SLICE_EN[2]) begin : g_slice_aalu_on
    hs_unit_dff_noreset_ce #(
        .DATA_TYPE(aalu_s1_s2_dp_s)
    )
    aalu_s1_s2_pipe_inst
    (
        .clk (clk        ),
        .ce  (pipe_en    ),
        .din (aalu_s1_out),
        .dout(aalu_s2_in )
    );
end : g_slice_aalu_on
else begin : g_slice_aalu_off
    // Connect intra stage signals directly
    assign aalu_s2_in             = aalu_s1_out;
end : g_slice_aalu_off
`GENERATE_END

// Pipeline slice between AALU and renorm
hs_unit_dff_noreset_ce #(
    .DATA_TYPE(aalu_renorm_dp_s)
)
aalu_renorm_pipe_inst
(
    .clk (clk      ),
    .ce  (pipe_en  ),
    .din (aalu_out ),
    .dout(renorm_in)
);

// Stage IV: Result renormalization
hsf3_renorm #(
    .MUL_EXPONENT_WIDTH(MUL_EXPONENT_WIDTH),
    .MUL_MANTISSA_WIDTH(MUL_MANTISSA_WIDTH),
    .ACC_EXPONENT_WIDTH(ACC_EXPONENT_WIDTH),
    .ACC_MANTISSA_WIDTH(ACC_MANTISSA_WIDTH),
    .EN_FTZ_MODE       (EN_DAZ_FTZ_MODE   )
)
renorm_inst (
    .mant_sum_in       (renorm_in.mant_sum       ),
    .exp_base_in       (renorm_in.exp_base       ),
    .flags_in          (renorm_in.flags          ),

    .s1_mant_sum_out   (renorm_s1_out.mant_sum   ),
    .s1_exp_base_out   (renorm_s1_out.exp_base   ),
    .s1_fine_offset_out(renorm_s1_out.fine_offset),
    .s1_group_sel_out  (renorm_s1_out.group_sel  ),
    .s1_lead_hi_out    (renorm_s1_out.lead_hi    ),
    .s1_flags_out      (renorm_s1_out.flags      ),

    .s2_mant_sum_in    (renorm_s2_in.mant_sum    ),
    .s2_exp_base_in    (renorm_s2_in.exp_base    ),
    .s2_fine_offset_in (renorm_s2_in.fine_offset ),
    .s2_group_sel_in   (renorm_s2_in.group_sel   ),
    .s2_lead_hi_in     (renorm_s2_in.lead_hi     ),
    .s2_flags_in       (renorm_s2_in.flags       ),

    .coarse_window_out (renorm_out.coarse_window ),
    .fine_offset_out   (renorm_out.fine_offset   ),
    .coarse_sticky_out (renorm_out.coarse_sticky ),
    .exp_rnd_out       (renorm_out.exp_rnd       ),
    .flags_out         (renorm_out.flags         )
);

`GENERATE_START
// Intra-stage slice of Renorm: S1 and S2
if (SLICE_EN[3]) begin : g_slice_renorm_on
    hs_unit_dff_noreset_ce #(
        .DATA_TYPE(renorm_s1_s2_dp_s)
    )
    renorm_s1_s2_pipe_inst
    (
        .clk (clk          ),
        .ce  (pipe_en      ),
        .din (renorm_s1_out),
        .dout(renorm_s2_in )
    );
end : g_slice_renorm_on
else begin : g_slice_renorm_off
    // Connect intra-stage signals directly
    assign renorm_s2_in           = renorm_s1_out;
end : g_slice_renorm_off
`GENERATE_END

// Pipeline slice between renorm and rnd_pack
hs_unit_dff_noreset_ce #(
    .DATA_TYPE(renorm_rnd_pack_dp_s)
)
renorm_rnd_pack_pipe_inst
(
    .clk (clk        ),
    .ce  (pipe_en    ),
    .din (renorm_out ),
    .dout(rnd_pack_in)
);

// Stage V: Round and pack the result
hsf3_rnd_pack #(
    .MUL_EXPONENT_WIDTH(MUL_EXPONENT_WIDTH),
    .MUL_MANTISSA_WIDTH(MUL_MANTISSA_WIDTH),
    .ACC_EXPONENT_WIDTH(ACC_EXPONENT_WIDTH),
    .ACC_MANTISSA_WIDTH(ACC_MANTISSA_WIDTH),
    .FP_ROUND_MODE     (FP_ROUND_MODE     ),
    .EN_FTZ_MODE       (EN_DAZ_FTZ_MODE   )
)
rnd_pack_inst (
    .coarse_window_in   (rnd_pack_in.coarse_window    ),
    .fine_offset_in     (rnd_pack_in.fine_offset      ),
    .coarse_sticky_in   (rnd_pack_in.coarse_sticky    ),
    .exp_rnd_in         (rnd_pack_in.exp_rnd          ),
    .flags_in           (rnd_pack_in.flags            ),

    .s1_mant_pre_rnd_out(rnd_pack_s1_out.mant_pre_rnd ),
    .s1_grs_out         (rnd_pack_s1_out.grs          ),
    .s1_exp_rnd_out     (rnd_pack_s1_out.exp_rnd      ),
    .s1_flags_out       (rnd_pack_s1_out.flags        ),

    .s2_mant_pre_rnd_in (rnd_pack_s2_in.mant_pre_rnd  ),
    .s2_grs_in          (rnd_pack_s2_in.grs           ),
    .s2_exp_rnd_in      (rnd_pack_s2_in.exp_rnd       ),
    .s2_flags_in        (rnd_pack_s2_in.flags         ),

    .result_out         (rnd_pack_out.result          ),
    .exception_out      (rnd_pack_out.exception_flags )
);

`GENERATE_START
// Intra-stage slice of Rnd/Pack: S1 and S2
if (SLICE_EN[4]) begin : g_slice_rnd_pack_on
    hs_unit_dff_noreset_ce #(
        .DATA_TYPE(rnd_pack_s1_s2_dp_s)
    )
    rnd_pack_s1_s2_pipe_inst
    (
        .clk (clk            ),
        .ce  (pipe_en        ),
        .din (rnd_pack_s1_out),
        .dout(rnd_pack_s2_in )
    );
end : g_slice_rnd_pack_on
else begin : g_slice_rnd_pack_off
    // Connect intra stage signals directly
    assign rnd_pack_s2_in          = rnd_pack_s1_out;
end : g_slice_rnd_pack_off
`GENERATE_END

// Pipeline slice (final skid buffer) between rnd_pack and output
hs_dpath_skid_buffer #(
    .FULL_THROUGHPUT(BOOL_TRUE               ),
    // Last pipe's control signal register can be enabled by
    // user's option
    .CTRL_PIPE      (EN_LAST_CTRL_PIPE       ),
    .DATA_PIPE      (BOOL_TRUE               ),
    .STROBE_UNIT    ($bits(rnd_pack_out_dp_s)),
    .DATA_TYPE      (rnd_pack_out_dp_s       )
)
rnd_pack_out_pipe_inst
(
    .clk       (clk           ),
    .aresetn   (aresetn       ),
    .in_data   (rnd_pack_out  ),
    .in_valid  (out_skid_valid),
    .in_last   ('0            ),
    .in_ready  (out_skid_ready),
    .in_strobe ('0            ),
    .out_data  (output_dp     ),
    .out_valid (result_valid  ),
    .out_last  (              ),
    .out_ready (result_ready  ),
    .out_strobe(              )
);

assign result_out                       = output_dp.result;
assign exception_out                    = |output_dp.exception_flags;
assign nan_out                          = output_dp.exception_flags.is_nan;
assign inf_out                          = output_dp.exception_flags.is_inf;

endmodule : hsf3_fpfma_pipe

