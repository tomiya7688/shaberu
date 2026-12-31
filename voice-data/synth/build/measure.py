"""Sanity measurements over the generated dataset (no listening).

Writes:
  /home/user/voice-data/synth/stats.json      counts, duration, level, formant medians per label
  /home/user/voice-data/synth/licences.json   every licence id with the clips that depend on it
"""
import csv
import json
import os
from collections import Counter, defaultdict

import numpy as np
import soundfile as sf

OUT = "/home/user/voice-data/synth"
FS = 16000


def lpc(x, order):
    x = x * np.hamming(len(x))
    r = np.correlate(x, x, mode="full")[len(x) - 1:len(x) + order]
    if r[0] <= 1e-12:
        return None
    r[0] *= 1.0001
    a = np.zeros(order + 1); a[0] = 1.0
    e = r[0]
    for i in range(1, order + 1):
        acc = r[i] + np.dot(a[1:i], r[i - 1:0:-1])
        k = -acc / e
        a_new = a.copy()
        a_new[1:i] = a[1:i] + k * a[i - 1:0:-1]
        a_new[i] = k
        a = a_new
        e *= (1 - k * k)
        if e <= 0:
            break
    return a


def formants_frame(x):
    a = lpc(x, 14)
    if a is None:
        return []
    roots = np.roots(a)
    roots = roots[np.imag(roots) > 0]
    f = np.angle(roots) * FS / (2 * np.pi)
    bw = -np.log(np.abs(roots)) * FS / np.pi
    keep = (f > 150) & (f < 4000) & (bw < 300)
    return sorted(f[keep])


def clip_formants(x):
    """Median F1,F2,F3 over steady central frames of a clip (Hz), plus LF energy share."""
    n = len(x)
    win, hop = int(0.025 * FS), int(0.01 * FS)
    if n < win * 3:
        return None
    rows = []
    rms_all = []
    for s in range(0, n - win, hop):
        seg = x[s:s + win]
        rms_all.append(np.sqrt(np.mean(seg ** 2)) + 1e-12)
    rms_all = np.array(rms_all)
    thr = rms_all.max() * 0.3
    idx = np.where(rms_all > thr)[0]
    if idx.size == 0:
        return None
    lo, hi = idx[0], idx[-1]
    span = hi - lo
    core = range(lo + int(0.2 * span), max(lo + int(0.2 * span) + 1, hi - int(0.2 * span)))
    for j in core:
        s = j * hop
        seg = x[s:s + win]
        if len(seg) < win:
            continue
        fs = formants_frame(seg)
        if len(fs) >= 3:
            rows.append(fs[:3])
    if len(rows) < 3:
        return None
    rows = np.array(rows)
    med = np.median(rows, axis=0)
    spec = np.abs(np.fft.rfft(x * np.hanning(len(x)), 8192)) ** 2
    freqs = np.fft.rfftfreq(8192, 1 / FS)
    lf = spec[(freqs >= 150) & (freqs <= 400)].sum()
    tot = spec[(freqs >= 50) & (freqs <= 4000)].sum() + 1e-12
    return dict(F1=float(med[0]), F2=float(med[1]), F3=float(med[2]), lf_share=float(lf / tot))


def main():
    rows = list(csv.DictReader(open(os.path.join(OUT, "manifest.csv"), encoding="utf-8")))
    print("clips in manifest:", len(rows))

    stats = dict(n_clips=len(rows))
    stats["by_label_split"] = {f"{k[0]}|{k[1]}": v for k, v in Counter((r["label"], r["split"]) for r in rows).items()}
    stats["by_label"] = dict(Counter(r["label"] for r in rows))
    stats["by_method"] = dict(Counter(r["method"] for r in rows))
    stats["by_engine"] = dict(Counter(r["engine"] for r in rows))
    stats["by_nasal_variant"] = dict(Counter(r["nasal_variant"] for r in rows if r["label"] == "n"))
    stats["by_style"] = dict(Counter(r["style"] for r in rows))
    stats["by_vtype"] = dict(Counter(r["vtype"] for r in rows))
    stats["n_voice_ids"] = len({r["voice_id"] for r in rows})
    stats["voice_ids_test"] = sorted({r["voice_id"] for r in rows if r["split"] == "test"})
    stats["n_voice_ids_test"] = len(stats["voice_ids_test"])

    # leakage check: no voice group appears in both splits
    g = defaultdict(set)
    for r in rows:
        g[r["voice_group"]].add(r["split"])
    stats["voice_group_in_both_splits"] = sorted(k for k, v in g.items() if len(v) > 1)

    # per-clip measurements
    dur, peak, rms, clipped, nan_ct, silent = [], [], [], 0, 0, 0
    fm = defaultdict(list)  # (label, nvar) -> list of formant dicts
    per_method_fm = defaultdict(list)
    dur_by_label = defaultdict(list)
    for r in rows:
        x, sr = sf.read(os.path.join(OUT, r["path"]), dtype="float64")
        assert sr == FS, (r["path"], sr)
        if np.isnan(x).any():
            nan_ct += 1
        d = len(x) / sr
        dur.append(d)
        dur_by_label[r["label"]].append(d)
        pk = float(np.max(np.abs(x)))
        peak.append(pk)
        rms.append(float(np.sqrt(np.mean(x ** 2))))
        if pk >= 0.999:
            clipped += 1
        if np.sqrt(np.mean(x ** 2)) < 1e-4:
            silent += 1
        m = clip_formants(x)
        if m is not None:
            key = (r["label"], r["nasal_variant"] if r["label"] == "n" else "")
            fm[key].append(m)
            per_method_fm[(r["label"], r["method"])].append(m["F1"])

    dur = np.array(dur)
    stats["duration_s"] = dict(min=round(float(dur.min()), 3), max=round(float(dur.max()), 3),
                               mean=round(float(dur.mean()), 3),
                               in_0p2_to_1p5=int(np.sum((dur >= 0.2) & (dur <= 1.5))),
                               out_of_range=int(np.sum((dur < 0.2) | (dur > 1.5))))
    stats["peak_dbfs_median"] = round(float(20 * np.log10(np.median(peak))), 2)
    stats["rms_dbfs_median"] = round(float(20 * np.log10(np.median(rms))), 2)
    stats["clipped_clips(|x|>=0.999)"] = clipped
    stats["nan_clips"] = nan_ct
    stats["silent_clips"] = silent
    stats["duration_by_label_mean"] = {k: round(float(np.mean(v)), 3) for k, v in dur_by_label.items()}

    fm_out = {}
    for (lab, nv), lst in sorted(fm.items()):
        key = lab if not nv else f"{lab}-{nv}"
        F1 = [m["F1"] for m in lst]; F2 = [m["F2"] for m in lst]; F3 = [m["F3"] for m in lst]
        LF = [m["lf_share"] for m in lst]
        fm_out[key] = dict(n=len(lst),
                           F1_median=round(float(np.median(F1))), F1_iqr=[round(float(np.percentile(F1, 25))), round(float(np.percentile(F1, 75)))],
                           F2_median=round(float(np.median(F2))), F2_iqr=[round(float(np.percentile(F2, 25))), round(float(np.percentile(F2, 75)))],
                           F3_median=round(float(np.median(F3))),
                           lf150_400_energy_share_median=round(float(np.median(LF)), 3))
    stats["formants_per_label"] = fm_out

    # Vowel ordering sanity: a has highest F1; i lowest F1 and highest F2; o lowest F2
    try:
        vo = {v: fm_out[v] for v in "aeio"}
        stats["vowel_ordering_checks"] = dict(
            F1_a_highest=vo["a"]["F1_median"] == max(vo[v]["F1_median"] for v in "aeio"),
            F1_i_lowest=vo["i"]["F1_median"] == min(vo[v]["F1_median"] for v in "aeio"),
            F2_i_highest=vo["i"]["F2_median"] == max(vo[v]["F2_median"] for v in "aeio"),
            F2_o_lowest=vo["o"]["F2_median"] == min(vo[v]["F2_median"] for v in "aeio"),
        )
    except KeyError:
        pass

    # Nasal murmur check: n-class clips should carry more 150-400 Hz energy than vowels
    vow_lf = np.median([m["lf_share"] for lab in "aeio" for m in fm.get((lab, ""), [])] or [np.nan])
    n_lf = np.median([m["lf_share"] for k in fm if k[0] == "n" for m in fm[k]] or [np.nan])
    stats["nasal_lf_energy_share_median"] = dict(vowels=round(float(vow_lf), 3), nasal=round(float(n_lf), 3))

    # Method vs F1 (vowel) sanity
    stats["F1_median_by_label_method"] = {f"{k[0]}|{k[1]}": round(float(np.median(v))) for k, v in per_method_fm.items()}

    with open(os.path.join(OUT, "stats.json"), "w", encoding="utf-8") as f:
        json.dump(stats, f, ensure_ascii=False, indent=1)

    # ----- licences: which clips depend on which licence ----------------------------
    lic = defaultdict(lambda: dict(clips=0, clips_train=0, clips_test=0, methods=Counter(), engines=Counter()))
    for r in rows:
        for L in (r["licence_source"], r["licence_tool"]):
            e = lic[L]
            e["clips"] += 1
            e["clips_train" if r["split"] == "train" else "clips_test"] += 1
            e["methods"][r["method"]] += 1
            e["engines"][r["engine"]] += 1
    text = {
        "ESPEAK-NG-GPL3": "espeak-ng 1.5x (GPL-3.0-or-later) with its bundled Japanese voice data (ja) and voice variants (+f1..+f5, +m1..+m7, +croak, +whisper, +whisperf, +klatt*). Source: Debian package espeak-ng-data.",
        "MBROLA-JP-RESTRICTED": "MBROLA Japanese diphone voices mb-jp1, mb-jp2, mb-jp3 (Debian mbrola-jp1/2/3). Copyright notice: use only with the MBROLA program, no sale or incorporation into a sold product without owner permission; otherwise freely distributable. Treat as non-commercial research use. Owners named in /usr/share/doc/mbrola-jp*/copyright.",
        "PIPER-HIFI-CAPTAIN-CC-BY-NC-SA-4.0": "Piper voice rhasspy/piper-voices ja_JP hi_fi_captain medium (2 speakers). Model card: dataset NICT hi-fi-captain, licence CC BY-NC-SA 4.0. Non-commercial, share-alike; clips derived from it are NC-SA.",
        "PIPER-KOKORO-CC0": "Piper voice rhasspy/piper-voices ja_JP kokoro medium (1 speaker). Model card: dataset Kokoro-Speech-Dataset, readings from LibriVox (public domain), licence CC0.",
        "PYOPENJTALK-HTS-UNVERIFIED": "pyopenjtalk 0.4.1 (MIT) wrapper; bundled HTS Japanese voice (mei-type) licence NOT verified in this session. Treat as unclear; do not redistribute these clips.",
        "SYNTH-OWN-CODE": "Formant / glottal source-filter synthesis written for this dataset (numpy/scipy). No third-party audio. Formant ranges are approximate published Japanese vowel values (facts, not copyrightable), not copied audio.",
        "WORLD-PYWORLD-UNVERIFIED": "Tool licence for WORLD vocoder analysis/synthesis via pyworld 0.3.5. WORLD upstream is a modified BSD-style licence; pyworld package metadata has an empty License field. Tool only; it does not add audio content. Listed for completeness on every WORLD-derived clip.",
        "NUMPY-SCIPY-BSD/OWN-CODE": "Tool licence for numpy/scipy synthesis code paths (BSD-style); the synthesis code is ours.",
    }
    out = {k: dict(description=text.get(k, ""), clips=v["clips"], clips_train=v["clips_train"],
                   clips_test=v["clips_test"], methods=dict(v["methods"]), engines=dict(v["engines"]))
           for k, v in sorted(lic.items())}
    with open(os.path.join(OUT, "licences.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)

    print(json.dumps(stats, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main()
