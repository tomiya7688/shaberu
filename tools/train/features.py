#!/usr/bin/env python3
"""Frame features for the neural recogniser. This is the Python mirror of voice/neural_classifier.gd and of
VoiceFeatures.log_mel; every change here must be made there too. tests/test_neural.gd checks the feature path and the
context contract (tools/train/test_context_parity.py checks the training side).

One frame = 30 ms of mono audio at the capture rate (any rate >= 8 kHz). Steps, in the game's order:
  1. Low-pass (windowed sinc, cutoff 7.2 kHz) and decimate to 16 kHz, per frame, edge-truncated, taps normalised.
  2. Pre-emphasis 0.97 (previous sample is 0 at the frame start), Hamming window over 480 samples, zero-pad to 512.
  3. |FFT|^2 over bins 0..256, 24 triangular mel filters 100-7600 Hz, natural log of max(power, 1e-10).
  4. Feature vector (25): the 24 log-mel values minus their mean (spectral shape, gain-invariant), then the mean
     itself (log energy, the loudness cue).
"""
import math

import numpy as np

RATE = 16000.0
FRAME = 480
NFFT = 512
NBINS = NFFT // 2 + 1
N_MEL = 24
F_LO = 100.0
F_HI = 7600.0
PREEMPH = 0.97
RESAMPLE_CUTOFF_HZ = 7200.0
RESAMPLE_HALF_TAPS = 12
FEAT_DIM = N_MEL + 1
# Lags of the stacked frames, in 30 ms frames back (train.py converts each to 3 grid rows of 10 ms). The shipped
# v3 weights were trained with 0..12 (0 to 360 ms). The game runs on consecutive frames (0 to 120 ms): see
# docs/voice-model-data.md, "Train/runtime context mismatch".
CONTEXT = [0, 3, 6, 9, 12]


def _hz_to_mel(f):
    return 2595.0 * math.log(1.0 + f / 700.0) / math.log(10.0)


def _mel_to_hz(m):
    return 700.0 * (10.0 ** (m / 2595.0) - 1.0)


def window():
    i = np.arange(FRAME)
    return (0.54 - 0.46 * np.cos(2.0 * math.pi * i / (FRAME - 1))).astype(np.float64)


def mel_matrix():
    m_lo, m_hi = _hz_to_mel(F_LO), _hz_to_mel(F_HI)
    pts = np.array([_mel_to_hz(m_lo + (m_hi - m_lo) * i / (N_MEL + 1)) for i in range(N_MEL + 2)])
    W = np.zeros((N_MEL, NBINS))
    f = np.arange(NBINS) * RATE / NFFT
    for m in range(N_MEL):
        lo, mid, hi = pts[m], pts[m + 1], pts[m + 2]
        up = (f > lo) & (f < mid)
        down = (f >= mid) & (f < hi)
        W[m, up] = (f[up] - lo) / (mid - lo)
        W[m, down] = (hi - f[down]) / (hi - mid)
    return W


def resample_matrix(n_in, rate):
    """Matrix M (m x n_in) such that M @ frame == the game's per-frame decimation to 16 kHz."""
    if rate <= RATE:
        return np.eye(n_in)
    m_out = int(math.floor(n_in * RATE / rate))
    M = np.zeros((m_out, n_in))
    fc = RESAMPLE_CUTOFF_HZ / rate
    for j in range(m_out):
        t = j * rate / RATE
        c = int(math.floor(t))
        lo = max(0, c - RESAMPLE_HALF_TAPS + 1)
        hi = min(n_in, c + RESAMPLE_HALF_TAPS + 1)
        idx = np.arange(lo, hi)
        tau = idx - t
        px = 2.0 * fc * tau
        sinc = np.where(px == 0.0, 1.0, np.sin(np.pi * px) / np.where(px == 0.0, 1.0, np.pi * px))
        h = 2.0 * fc * sinc * (0.5 + 0.5 * np.cos(np.pi * tau / RESAMPLE_HALF_TAPS))
        h = h / h.sum()
        M[j, lo:hi] = h
    return M


_W = None
_WIN = None


def _consts():
    global _W, _WIN
    if _W is None:
        _W = mel_matrix()
        _WIN = window()
    return _W, _WIN


def features_from_frames(frames16k):
    """frames16k: (N, 480) array of 16 kHz frames (already decimated). Returns (N, 25) float64 features."""
    W, win = _consts()
    x = np.asarray(frames16k, dtype=np.float64)
    if x.shape[1] < FRAME:
        x = np.pad(x, ((0, 0), (0, FRAME - x.shape[1])))
    x = x[:, :FRAME]
    prev = np.concatenate([np.zeros((x.shape[0], 1)), x[:, :-1]], axis=1)
    e = (x - PREEMPH * prev) * win
    buf = np.zeros((x.shape[0], NFFT))
    buf[:, :FRAME] = e
    spec = np.fft.rfft(buf, axis=1)
    pw = spec.real ** 2 + spec.imag ** 2
    logmel = np.log(np.maximum(pw @ W.T, 1e-10))
    mean = logmel.mean(axis=1, keepdims=True)
    return np.concatenate([logmel - mean, mean], axis=1)


def features_from_rate_frames(frames, rate):
    """frames: (N, n) raw frames at `rate`. Applies the per-frame decimation, then features_from_frames."""
    frames = np.asarray(frames, dtype=np.float64)
    M = resample_matrix(frames.shape[1], rate)
    return features_from_frames(frames @ M.T)
