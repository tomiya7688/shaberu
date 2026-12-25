#!/usr/bin/env python3
"""Training/runtime context contract (run: python3 -m unittest tools/train/test_context_parity.py).

The game runs on consecutive, non-overlapping 30 ms frames and stacks the frames at the lags in the weights file's
context_steps (30 ms units). Training cuts 30 ms frames on a 10 ms grid and reads lag k at grid row idx - 3k.
These tests fail if the two disagree about which audio forms the context of each frame.
tests/test_neural.gd checks the same contract end to end (GDScript logits against the training code's logits).
"""
import os
import sys
import unittest

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_dataset as MD  # noqa: E402  (frames_48k: the 10 ms grid used for the dataset)
import train as T  # noqa: E402

RUNTIME_FRAME_48K = 1440  # 30 ms at 48 kHz, as VoiceInput cuts it
GRID_ROWS_PER_STEP = 3  # 30 ms / 10 ms


class ContextParity(unittest.TestCase):
    def test_runtime_frames_are_every_third_grid_row(self):
        x = np.random.default_rng(0).standard_normal(RUNTIME_FRAME_48K * 12)
        grid = MD.frames_48k(x)
        for s in range(11):
            self.assertTrue(np.array_equal(grid[GRID_ROWS_PER_STEP * s],
                                           x[RUNTIME_FRAME_48K * s:RUNTIME_FRAME_48K * (s + 1)]),
                            f"grid row {GRID_ROWS_PER_STEP * s} is not runtime frame {s}")

    def test_training_context_is_the_runtime_history(self):
        for lags in ([0, 1, 2, 3, 4], [0, 3, 6, 9, 12]):
            n = 40
            utt = np.zeros(3 * n, dtype=np.int64)  # one utterance on the grid
            idx = GRID_ROWS_PER_STEP * np.arange(n)  # the runtime frames, as grid rows
            ctx = T.context_index(utt, idx, lags)
            for t in range(n):
                # The runtime keeps its history newest first and repeats the first frame before it fills.
                want = [GRID_ROWS_PER_STEP * max(t - k, 0) for k in lags]
                self.assertEqual(ctx[t].tolist(), want, f"lags {lags}, frame {t}")


if __name__ == "__main__":
    unittest.main()
