#+FHDR--------------------------------------------------------------------
# Copyright 2025-2026 Hasunosora IC Design Club
# SPDX-License-Identifier: Apache-2.0
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
# http://www.apache.org/licenses/LICENSE-2.0
#-------------------------------------------------------------------------
# FILE NAME: fma_scoreboard.py
# AUTHOR:    Onodera Tsusaki
# EMAIL:     apertureelectronic@outlook.com
#-------------------------------------------------------------------------
# RELEASE VERSION: 1.0
# VERSION DESCRIPTION: First Edition
#-------------------------------------------------------------------------
# RELEASES:
# VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
# 1.0        O. Tsusaki    2026/12/08    First Edition
#-------------------------------------------------------------------------
# PURPOSE: Reference-model scoreboard for the FMA DUV in cocotb tests.
#
#-FHDR--------------------------------------------------------------------

from __future__ import annotations

from collections import Counter, deque

from fma_transactions import FmaInput, FmaOutput


class FmaScoreboard:
    def __init__(
        self,
        mul_exponent_width: int,
        mul_mantissa_width: int,
        acc_exponent_width: int,
        acc_mantissa_width: int,
        predictor,
        context: str = "",
    ):
        assert predictor is not None, "FmaScoreboard requires a predictor"
        mul_width = 1 + mul_exponent_width + mul_mantissa_width
        acc_width = 1 + acc_exponent_width + acc_mantissa_width
        self.mul_hex_digits = (mul_width + 3) // 4
        self.acc_hex_digits = (acc_width + 3) // 4
        self.mul_magnitude_mask = (1 << (mul_width - 1)) - 1
        self.mul_min_normal = 1 << mul_mantissa_width
        self.mul_inf_mag = ((1 << mul_exponent_width) - 1) << mul_mantissa_width
        self.acc_magnitude_mask = (1 << (acc_width - 1)) - 1
        self.acc_min_normal = 1 << acc_mantissa_width
        self.acc_inf_mag = ((1 << acc_exponent_width) - 1) << acc_mantissa_width
        self.predictor = predictor
        self.context = context
        self.expected_queue: deque[tuple[FmaInput, int]] = deque()
        self.coverage: Counter[tuple[str, str, str, str]] = Counter()
        self.checked = 0

    @property
    def pending(self) -> int:
        return len(self.expected_queue)

    def reset(self) -> None:
        self.expected_queue.clear()
        self.coverage.clear()
        self.checked = 0

    def push_expected(self, inputs: FmaInput) -> None:
        expected = self.predictor(inputs.op_a, inputs.op_b, inputs.op_c)
        self.expected_queue.append((inputs, expected))

    def check_one(self, actual: FmaOutput, cycle: int) -> None:
        assert self.expected_queue, (
            f"{self.context}: unexpected output at cycle {cycle}: {actual.as_tuple()}"
        )
        inputs, bits = self.expected_queue.popleft()
        category = self._classify_acc(bits)
        nan, inf = int(category == "nan"), int(category == "inf")
        expected = (bits, nan, inf, nan | inf)
        actual_bits = actual.as_tuple()
        assert actual_bits == expected, (
            f"{self.context} transaction={self.checked + 1} cycle={cycle}: "
            f"{self._hex_mul(inputs.op_a)} * {self._hex_mul(inputs.op_b)} "
            f"+ {self._hex_acc(inputs.op_c)} "
            f"got {self._hex_acc(actual.result)} flags={actual_bits[1:]} "
            f"expected {self._hex_acc(bits)} flags={expected[1:]} (NaN, Inf, exception)"
        )
        classes = (
            self._classify_mul(inputs.op_a),
            self._classify_mul(inputs.op_b),
            self._classify_acc(inputs.op_c),
        )
        self.coverage[(*classes, category)] += 1
        self.checked += 1

    def _classify_mul(self, bits: int) -> str:
        return self._classify(bits, self.mul_magnitude_mask, self.mul_min_normal, self.mul_inf_mag)

    def _classify_acc(self, bits: int) -> str:
        return self._classify(bits, self.acc_magnitude_mask, self.acc_min_normal, self.acc_inf_mag)

    @staticmethod
    def _classify(bits: int, magnitude_mask: int, min_normal: int, inf_mag: int) -> str:
        magnitude = bits & magnitude_mask
        if magnitude >= inf_mag:
            return "nan" if magnitude > inf_mag else "inf"
        if magnitude < min_normal:
            return "subnormal" if magnitude else "zero"
        return "normal"

    def _hex_mul(self, bits: int) -> str:
        return f"0x{bits:0{self.mul_hex_digits}X}"

    def _hex_acc(self, bits: int) -> str:
        return f"0x{bits:0{self.acc_hex_digits}X}"
