#!/usr/bin/env python3
"""Offline (whole-clip) decoding with sherpa-onnx for:
  zipformer  : ReazonSpeech zipformer RNN-T (Apache-2.0), int8 ONNX
  whisper    : whisper-tiny multilingual ONNX (MIT), language=ja
Usage: run_sherpa_offline.py {zipformer|whisper} [threads]
Records pred from the whole clip and CPU time per clip. Offline models have no streaming latency:
the first result needs the whole utterance, so their latency is >= the clip's speech length plus
decode time; decode time is reported separately.
"""
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import common  # noqa: E402
import sherpa_onnx  # noqa: E402

DL = os.path.join(common.ROOT, "downloads")


def make(kind, threads):
    if kind == "zipformer":
        d = os.path.join(DL, "sherpa_zipformer", "sherpa-onnx-zipformer-ja-reazonspeech-2024-08-01")
        return sherpa_onnx.OfflineRecognizer.from_transducer(
            encoder=os.path.join(d, "encoder-epoch-99-avg-1.int8.onnx"),
            decoder=os.path.join(d, "decoder-epoch-99-avg-1.int8.onnx"),
            joiner=os.path.join(d, "joiner-epoch-99-avg-1.int8.onnx"),
            tokens=os.path.join(d, "tokens.txt"),
            num_threads=threads, sample_rate=16000, feature_dim=80,
            decoding_method="greedy_search")
    if kind == "whisper":
        d = os.path.join(DL, "sherpa_whisper_tiny", "sherpa-onnx-whisper-tiny")
        return sherpa_onnx.OfflineRecognizer.from_whisper(
            encoder=os.path.join(d, "tiny-encoder.int8.onnx"),
            decoder=os.path.join(d, "tiny-decoder.int8.onnx"),
            tokens=os.path.join(d, "tiny-tokens.txt"),
            language="ja", task="transcribe", num_threads=threads)
    raise SystemExit("unknown model " + kind)


def main():
    kind = sys.argv[1]
    threads = int(sys.argv[2]) if len(sys.argv) > 2 else 4
    rec = make(kind, threads)
    rows = [r for r in common.load_manifest() if r["file"]]
    out = []
    t_all0 = time.perf_counter()
    for r in rows:
        audio = common.read_wav16(os.path.join(common.CLIPS16, r["file"]))
        s = rec.create_stream()
        s.accept_waveform(16000, audio)
        t0c = time.process_time()
        t0 = time.perf_counter()
        rec.decode_stream(s)
        wall = time.perf_counter() - t0
        cpu = time.process_time() - t0c
        text = s.result.text
        pred = common.to_label(text)
        out.append({"file": r["file"], "voice": r["voice"], "kana": r["kana"], "held": r["held"],
                    "dur": r["dur"], "level": r["level"], "noise": r["noise"],
                    "expected": r["expected_sound"], "text": text, "pred": pred,
                    "cpu": round(cpu, 4), "wall": round(wall, 4), "lat": None})
    name = {"zipformer": "sherpa_zipformer_reazon", "whisper": "sherpa_whisper_tiny"}[kind]
    with open(os.path.join(common.ROOT, "results", name + ".json"), "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
    print("%s, %d threads, total wall %.1fs" % (kind, threads, time.perf_counter() - t_all0))
    print(common.fmt_summary(common.score(out)))
    cpus = sorted(x["cpu"] for x in out)
    walls = sorted(x["wall"] for x in out)
    print("  decode CPU per 3 s clip: median=%.3fs p90=%.3fs" % (cpus[len(cpus) // 2], cpus[int(len(cpus) * 0.9)]))
    print("  decode wall per 3 s clip: median=%.3fs p90=%.3fs" % (walls[len(walls) // 2], walls[int(len(walls) * 0.9)]))


if __name__ == "__main__":
    main()
