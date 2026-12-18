#+FHDR--------------------------------------------------------------------
# Copyright 2025-2026 Hasunosora IC Design Club
# SPDX-License-Identifier: Apache-2.0
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
# http://www.apache.org/licenses/LICENSE-2.0
#-------------------------------------------------------------------------
# FILE NAME: cocotb_hsf3_fpfma_pipe.py
# AUTHOR:    Onodera Tsusaki
# EMAIL:     apertureelectronic@outlook.com
#-------------------------------------------------------------------------
# RELEASE VERSION: 1.0
# VERSION DESCRIPTION: First Edition
#-------------------------------------------------------------------------
# RELEASES:
# VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
# 1.0        O. Tsusaki    2026/12/10    First Edition
#-------------------------------------------------------------------------
# PURPOSE: Cocotb unit tests for hsf3_fpfma_pipe RTL module.
#
#-FHDR--------------------------------------------------------------------

from __future__ import annotations

from dataclasses import dataclass
from itertools import product

import cocotb

from floating_point import FloatingPoint, FloatingPointRoundingMode as Rounding
from fma_testbench import FmaTestbench
from fma_transactions import FmaInput
from hs_test.cocotb_utils import read_uint, settle, start_clock
from hs_test.sim_config import SimConfig, get_sim_config


@dataclass(frozen=True)
class FpFormat:
    exp_bits: int
    mant_bits: int

    @property
    def width(self) -> int:
        return 1 + self.exp_bits + self.mant_bits

    @property
    def exp_max(self) -> int:
        return (1 << self.exp_bits) - 1

    @property
    def bias(self) -> int:
        return self.exp_max // 2

    @property
    def min_normal(self) -> int:
        # Bit pattern of the smallest positive normal number (exp=1, frac=0).
        return 1 << self.mant_bits

    @property
    def sign_bit(self) -> int:
        return 1 << (self.exp_bits + self.mant_bits)

    @property
    def inf(self) -> int:
        return self.exp_max << self.mant_bits

    def encode_pow2(self, biased_exp: int) -> int:
        """Encode 2^(biased_exp - bias) as unsigned magnitude bits, or 0 on underflow."""
        if 1 <= biased_exp < self.exp_max:
            return biased_exp << self.mant_bits
        if 1 - self.mant_bits <= biased_exp <= 0:
            return self.min_normal >> (1 - biased_exp)
        return 0


@dataclass(frozen=True)
class Format:
    mul: FpFormat
    acc: FpFormat
    mode: Rounding
    en_last_ctrl_pipe: bool
    en_daz_ftz_mode: bool
    latency: int
    manual_slice: int

    @property
    def add_low_width(self) -> int:
        return max(2 * self.mul.mant_bits + 2, self.acc.mant_bits + 4)

    @property
    def aligned_width(self) -> int:
        return self.add_low_width + (self.acc.mant_bits + 3)

    @property
    def capacity(self) -> int:
        # Enabling last-stage control pipe turns the final slice into a 2-entry skid buffer.
        return self.latency + int(self.en_last_ctrl_pipe)


async def _read_format(duv) -> Format:
    await settle()

    fmt = Format(
        mul=FpFormat(
            exp_bits=read_uint(duv.tb_mul_exponent_width),
            mant_bits=read_uint(duv.tb_mul_mantissa_width),
        ),
        acc=FpFormat(
            exp_bits=read_uint(duv.tb_acc_exponent_width),
            mant_bits=read_uint(duv.tb_acc_mantissa_width),
        ),
        mode=Rounding(read_uint(duv.tb_fp_round_mode)),
        en_last_ctrl_pipe=bool(read_uint(duv.tb_en_last_ctrl_pipe)),
        en_daz_ftz_mode=bool(read_uint(duv.tb_en_daz_ftz_mode)),
        latency=read_uint(duv.tb_pipeline_latency),
        manual_slice=read_uint(duv.tb_manual_slice),
    )

    for label, fp in (("MUL", fmt.mul), ("ACC", fmt.acc)):
        assert 1 <= fp.exp_bits <= 32 and 1 <= fp.mant_bits <= 128, (
            f"Unsupported RTL {label} format {fmt}"
        )
    assert 5 <= fmt.latency <= 10, f"Invalid pipeline latency {fmt.latency}"
    assert 0 <= fmt.manual_slice <= 0x1F, f"Invalid manual slice mask {fmt.manual_slice:#x}"
    for port in (duv.op_a_in, duv.op_b_in):
        assert len(port) == fmt.mul.width, f"MUL port width {len(port)} disagrees with {fmt}"
    for port in (duv.op_c_in, duv.result_out):
        assert len(port) == fmt.acc.width, f"ACC port width {len(port)} disagrees with {fmt}"

    return fmt


async def _make_testbench(
    duv,
    tag: str,
    fmt: Format | None = None,
) -> tuple[FmaTestbench, Format, SimConfig]:
    if fmt is None:
        fmt = await _read_format(duv)

    cfg = get_sim_config()
    context = (
        f"MUL=E{fmt.mul.exp_bits}M{fmt.mul.mant_bits} "
        f"ACC=E{fmt.acc.exp_bits}M{fmt.acc.mant_bits} "
        f"mode={fmt.mode.name} ctrl_pipe={int(fmt.en_last_ctrl_pipe)} "
        f"daz_ftz={int(fmt.en_daz_ftz_mode)} lat={fmt.latency} "
        f"slice={fmt.manual_slice:#07b} seed={cfg.seed}"
    )
    cocotb.log.info("Test %s: %s", tag, context)

    bench = FmaTestbench(
        duv,
        mul_exponent_width=fmt.mul.exp_bits,
        mul_mantissa_width=fmt.mul.mant_bits,
        acc_exponent_width=fmt.acc.exp_bits,
        acc_mantissa_width=fmt.acc.mant_bits,
        pipeline_latency=fmt.latency,
        predictor=lambda a, b, c: FloatingPoint.fma_bits(
            fmt.mul.mant_bits,
            fmt.mul.exp_bits,
            fmt.acc.mant_bits,
            fmt.acc.exp_bits,
            a,
            b,
            c,
            fmt.mode,
            fmt.en_daz_ftz_mode,
        ),
        source_rng=cfg.make_rng(f"{tag}.source"),
        sink_rng=cfg.make_rng(f"{tag}.sink"),
        max_stall_cycles=int(cfg.extra.get("max_stall_cycles", 1024)),
        min_drain_cycles=int(cfg.extra.get("min_drain_cycles", 64)),
        context=context,
    )
    start_clock(duv.clk)
    return bench, fmt, cfg


def _boundary_signed_values(fp: FpFormat) -> list[int]:
    min_subnormal = 1
    max_subnormal = fp.min_normal - 1
    max_finite = fp.inf - 1
    min_nan = fp.inf | 1
    max_nan = fp.inf | max_subnormal
    magnitudes = {0, min_subnormal, max_subnormal, max_finite, fp.inf, min_nan, max_nan}
    if fp.exp_max > 1:
        one = fp.encode_pow2(fp.bias)
        magnitudes.update((fp.min_normal, fp.min_normal + 1, max_finite - 1))
        magnitudes.update((one - 1, one, one + 1))
    return sorted(magnitudes | {value | fp.sign_bit for value in magnitudes})


def _directed_vectors(fmt: Format):
    mul, acc = fmt.mul, fmt.acc

    # Part 1: Cartesian product of special values and boundary magnitudes (both signs).
    mul_signed = _boundary_signed_values(mul)
    acc_signed = _boundary_signed_values(acc)
    for a, b, c in product(mul_signed, mul_signed, acc_signed):
        yield FmaInput(a, b, c)

    if mul.exp_max == 1 or acc.exp_max == 1:
        return

    # Part 2: Targeted cancellation, overflow rescue, subnormal rounding,
    # zero-padded low adder (PROD_GUARD_PAD > 0), and shift-jam boundary cases.
    mul_half, mul_one, mul_two = (mul.encode_pow2(mul.bias + off) for off in (-1, 0, 1))
    acc_one = acc.encode_pow2(acc.bias)
    mul_one_plus_ulp = mul_one | 1
    mul_just_below_one = mul_one - 1
    # Below 1.0, normal spacing is 0.5 ulp (so 1 - 1 ulp is two steps down);
    # for E=2 (bias=1), 1.0 borders subnormals directly where one step is already 1 ulp.
    mul_one_minus_ulp = mul_one - (2 if mul.bias > 1 else 1)
    mul_one_and_half = mul_one | (mul.min_normal >> 1)
    mul_max_finite = mul.inf - 1
    acc_max_finite = acc.inf - 1
    mul_max_subnormal = mul.min_normal - 1
    acc_half_ulp_at_one = acc.encode_pow2(acc.bias - acc.mant_bits - 1)
    acc_ulp_at_one = acc.encode_pow2(acc.bias - acc.mant_bits)

    cases = {
        (mul_one, mul_one, acc_one),                           # exact cancellation when C is negative
        (mul_one_plus_ulp, mul_one_minus_ulp, acc_one),        # low product bits survive cancellation
        (mul_one_plus_ulp, mul_one_plus_ulp, acc_one),
        (mul_max_finite, mul_one_plus_ulp, acc_max_finite),    # overflow / rescue across formats
        (mul_max_finite, mul_two, 0),
        (mul_max_finite, mul_one, acc_max_finite),             # overflow from addition
        (mul.min_normal, mul_just_below_one, 0),               # subnormal rounding / promotion
        (mul_max_subnormal, mul_one, 1),
        (1, mul_half, 0),                                      # half of smallest MUL subnormal
        (mul_one_plus_ulp, mul_one_and_half, 0),               # midpoint with and without tiny C
        (mul_one_plus_ulp, mul_one_and_half, 1),
        (mul_one, mul_one, acc_half_ulp_at_one),               # half an ACC ulp at 1.0
        (mul_one_plus_ulp, mul_one, acc_half_ulp_at_one),
        (mul_one, mul_one, acc_ulp_at_one),                    # exact 1 ACC ulp at 1.0 (pads into low bits)
    }

    # Probe C alignments around product LSB, padded low-bit boundaries, and shift-jam boundaries.
    gap_offsets = {
        1,
        2,
        acc.mant_bits,
        acc.mant_bits + 1,
        acc.mant_bits + 2,
        fmt.add_low_width - 1,
        fmt.add_low_width,
        fmt.add_low_width + 1,
        fmt.aligned_width - 1,
        fmt.aligned_width,
        fmt.aligned_width + 1,
    }
    for gap, direction in product(sorted(gap_offsets), (-1, 1)):
        addend = acc.encode_pow2(acc.bias + direction * gap)
        if addend:
            cases.add((mul_one_plus_ulp, mul_one_plus_ulp, addend))
            cases.add((mul_one, mul_one, addend))

    for (a, b, c), sign_a, sign_b, sign_c in product(
        sorted(cases), (0, mul.sign_bit), (0, mul.sign_bit), (0, acc.sign_bit)
    ):
        yield FmaInput(a | sign_a, b | sign_b, c | sign_c)
        # Also test swapped multiplicands (b * a + c) when A and B differ.
        if a != b or sign_a != sign_b:
            yield FmaInput(b | sign_b, a | sign_a, c | sign_c)


def _random_finite_vectors(fmt: Format, rng, count: int):
    # Mix 4 equal buckets:
    #   0: uniform finite exponents
    #   1: boundary exponents (subnormal / min normal / bias / max normal)
    #   2: near-cancellation (C close in magnitude to A*B with opposite sign)
    #   3: alignment shift-jam boundaries around +/- add_low_width and aligned_width gaps
    mul, acc = fmt.mul, fmt.acc
    mul_max_exp = mul.exp_max - 1
    acc_max_exp = acc.exp_max - 1
    mul_edges = sorted({0, min(1, mul_max_exp), mul.bias, max(0, mul_max_exp - 1), mul_max_exp})
    acc_edges = sorted({0, min(1, acc_max_exp), acc.bias, max(0, acc_max_exp - 1), acc_max_exp})
    gaps = (
        0,
        1,
        2,
        fmt.add_low_width - 1,
        fmt.add_low_width,
        fmt.add_low_width + 1,
        fmt.aligned_width - 1,
        fmt.aligned_width,
        fmt.aligned_width + 1,
    )
    for index in range(count):
        exp_a = rng.randint(0, mul_max_exp)
        exp_b = rng.randint(0, mul_max_exp)
        exp_c = rng.randint(0, acc_max_exp)
        sign_a = rng.choice((0, mul.sign_bit))
        sign_b = rng.choice((0, mul.sign_bit))
        sign_c = rng.choice((0, acc.sign_bit))
        bucket = index % 4
        if bucket == 1:
            exp_a = rng.choice(mul_edges)
            exp_b = rng.choice(mul_edges)
            exp_c = rng.choice(acc_edges)
        elif bucket in (2, 3):
            prod_exp = max(1, exp_a) + max(1, exp_b) - 2 * mul.bias + acc.bias
            if bucket == 2:
                exp_c = prod_exp + rng.choice((-1, 0, 1, 2))
                prod_sign_bit = (sign_a != sign_b)
                sign_c = 0 if prod_sign_bit else acc.sign_bit
            else:
                exp_c = prod_exp + rng.choice((-1, 1)) * rng.choice(gaps)
            exp_c = max(0, min(acc_max_exp, exp_c))
        a = (exp_a << mul.mant_bits) | rng.getrandbits(mul.mant_bits)
        b = (exp_b << mul.mant_bits) | rng.getrandbits(mul.mant_bits)
        c = (exp_c << acc.mant_bits) | rng.getrandbits(acc.mant_bits)
        yield FmaInput(a | sign_a, b | sign_b, c | sign_c)


@cocotb.test()
async def directed_extremes(duv) -> None:
    bench, fmt, cfg = await _make_testbench(duv, "fpfma.directed_extremes")
    await bench.reset(cycles=cfg.reset_cycles)
    await bench.run(_directed_vectors(fmt))


@cocotb.test()
async def random_binary(duv) -> None:
    bench, fmt, cfg = await _make_testbench(duv, "fpfma.random_binary")
    rng = cfg.make_rng("fpfma.random_binary.vectors")
    vectors = (
        FmaInput(
            rng.getrandbits(fmt.mul.width),
            rng.getrandbits(fmt.mul.width),
            rng.getrandbits(fmt.acc.width),
        )
        for _ in range(cfg.random_cycles)
    )
    await bench.reset(cycles=cfg.reset_cycles)
    await bench.run(vectors)


@cocotb.test()
async def random_finite(duv) -> None:
    bench, fmt, cfg = await _make_testbench(duv, "fpfma.random_finite")
    rng = cfg.make_rng("fpfma.random_finite.vectors")
    await bench.reset(cycles=cfg.reset_cycles)
    await bench.run(
        _random_finite_vectors(fmt, rng, cfg.random_cycles),
        source_probability=0.85,
        ready_probability=0.70,
    )


@cocotb.test()
async def exhaustive_small_width(duv) -> None:
    fmt = await _read_format(duv)
    cfg = get_sim_config()
    limit = int(cfg.extra.get("exhaustive_bits", 5))
    assert 0 <= limit <= 7, f"exhaustive_bits must be between 0 and 7, got {limit}"

    total_bits = 2 * fmt.mul.width + fmt.acc.width
    if total_bits > 3 * limit:
        cocotb.log.info(
            "MUL=E%dM%d (%db) ACC=E%dM%d (%db) total=%d bits exceeds %d-bit exhaustive limit; skipping",
            fmt.mul.exp_bits,
            fmt.mul.mant_bits,
            fmt.mul.width,
            fmt.acc.exp_bits,
            fmt.acc.mant_bits,
            fmt.acc.width,
            total_bits,
            3 * limit,
        )
        return

    bench, _, _ = await _make_testbench(duv, "fpfma.exhaustive_small", fmt)
    await bench.reset(cycles=cfg.reset_cycles)
    mul_space = range(1 << fmt.mul.width)
    acc_space = range(1 << fmt.acc.width)
    await bench.run(
        FmaInput(a, b, c) for a, b, c in product(mul_space, mul_space, acc_space)
    )


@cocotb.test()
async def flow_control(duv) -> None:
    bench, fmt, cfg = await _make_testbench(duv, "fpfma.flow_control")
    mul, acc = fmt.mul, fmt.acc
    stall_vectors = [
        FmaInput(mul.inf, 0, 1),
        FmaInput(mul.inf, 1, acc.inf | acc.sign_bit),
        FmaInput(1, 1, 0),
        FmaInput(1, 0, 1 | acc.sign_bit),
        FmaInput(mul.inf | 1, 1, 0),
        FmaInput(0, 0, acc.inf),
        FmaInput(mul.min_normal, mul.min_normal, 1),
        FmaInput(mul.inf - 1, 1, acc.sign_bit | 1),
    ]
    needed_stall_vectors = max(0, fmt.capacity + 2 - len(stall_vectors))
    if needed_stall_vectors:
        stall_rng = cfg.make_rng("fpfma.flow_control.stall")
        stall_vectors.extend(_random_finite_vectors(fmt, stall_rng, needed_stall_vectors))
    assert len(stall_vectors) > fmt.capacity, (
        f"Need > {fmt.capacity} stall_vectors to trigger backpressure"
    )

    # 1. Full-throughput streaming without backpressure: verify exact latency and II = 1.
    await bench.reset(cycles=cfg.reset_cycles)
    stream_rng = cfg.make_rng("fpfma.flow_control.stream")
    await bench.run(_random_finite_vectors(fmt, stream_rng, 32))
    assert bench.scoreboard.checked == 32 and bench.stalled_input == 0, bench.context
    assert bench.first_out_cycle - bench.first_in_cycle == fmt.latency, bench.context
    assert bench.last_out_cycle - bench.first_out_cycle + 1 == bench.scoreboard.checked, (
        bench.context
    )

    # 2. Fill pipeline under output backpressure until stalled, hold 4 cycles, then release.
    await bench.reset(cycles=cfg.reset_cycles)
    pending: FmaInput | None = None
    remaining: list[FmaInput] = []
    for idx, vector in enumerate(stall_vectors):
        if not await bench.step(vector, ready=False):
            pending = vector
            remaining = stall_vectors[idx + 1 :]
            break
    assert pending is not None, f"{bench.context}: pipeline did not stall under backpressure"
    for _ in range(4):
        assert not await bench.step(pending, ready=False), bench.context
    assert (
        bench.accepted == fmt.capacity and bench.stalled_input and bench.stalled_output
    ), bench.context
    await bench.run([pending, *remaining])
    assert bench.scoreboard.checked == len(stall_vectors), bench.context

    # 3. Reset with transactions in flight and confirm stale results are flushed.
    await bench.reset(cycles=cfg.reset_cycles)
    for vector in stall_vectors[: fmt.capacity]:
        assert await bench.step(vector, ready=False), bench.context
    assert bench.scoreboard.pending == fmt.capacity and bench.scoreboard.checked == 0, bench.context
    await bench.reset(cycles=cfg.reset_cycles)
    await bench.run(
        [
            FmaInput(0, 0, 0),
            FmaInput(1 | mul.sign_bit, 0, 0),
            FmaInput(mul.inf | 1, 1, 0),
        ]
    )
    assert bench.scoreboard.checked == 3, bench.context
