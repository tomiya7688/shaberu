#!/usr/bin/env python3
"""Builds the long stage 21 from sections, plus the section list the auto-play follows.
Run from the repository root."""
import json

# name: (width, solids [(x0, x1, y0, y1)], spikes [(x0, x1)], pits, fires, actor at column 10)
S = {
    "jumps": (26, [], [(8, 9)], [(18, 20)], [], False),
    "blocks": (26, [(8, 9, 14, 15), (17, 18, 14, 15)], [], [], [], False),
    "tunnel": (22, [(8, 15, 11, 14)], [], [], [], False),
    "sleeping_dog": (22, [], [(9, 9)], [], [], True),
    "shy_flower": (22, [(13, 13, 12, 15)], [], [], [], True),
    "daruma_watcher": (26, [], [], [], [], True),
    "slow_turtle": (26, [], [(12, 19)], [], [], True),
    "spring_frog": (24, [(13, 13, 11, 15)], [], [], [], True),
    "sneeze_elephant": (26, [], [], [(12, 17)], [], True),
    "big_ear_owl": (22, [], [], [], [], True),
    "charging_boar": (24, [], [], [], [], True),
    "ladder_giraffe": (26, [(19, 19, 10, 15)], [], [], [], True),
    "fan_lady": (22, [], [], [], [], True),
    "mimic_parrot": (22, [], [], [], [], True),
    "lost_chick": (24, [], [], [], [], True),
    "shrink_doctor": (24, [(14, 18, 12, 14)], [], [], [], True),
    "toll_keeper": (22, [], [], [], [], True),
    "mail_pigeon": (26, [], [], [], [], True),
    "giant_catfish": (28, [], [], [(13, 19)], [], True),
    "heavy_jizo": (22, [], [], [], [], True),
    "photographer": (26, [(20, 20, 10, 15)], [], [], [], True),
    "tag_boy": (22, [], [], [], [], True),
    "fire_octopus": (30, [], [], [], [(12, 24)], True),
}
# The order teaches one thing at a time: plain jumps, silence, riding, contraptions, then everything.
ORDER = ["jumps", "sleeping_dog", "shy_flower", "daruma_watcher", "blocks", "lost_chick",
         "checkpoint", "slow_turtle", "spring_frog", "sneeze_elephant", "big_ear_owl", "tunnel", "fan_lady",
         "checkpoint", "charging_boar", "ladder_giraffe", "mimic_parrot", "shrink_doctor", "toll_keeper",
         "checkpoint", "mail_pigeon", "giant_catfish", "heavy_jizo", "photographer", "tag_boy", "fire_octopus"]

rows = [[] for _ in range(18)]
actors, sections = [], []
col = 0


def add(width, solids=(), spikes=(), pits=(), fires=()):
    global col
    part = [["#" if y >= 16 else "."] * width for y in range(18)]
    for x0, x1, y0, y1 in solids:
        for y in range(y0, y1 + 1):
            part[y][x0:x1 + 1] = "#" * (x1 - x0 + 1)
    for chars, spans, ys in (("^", spikes, [15]), ("F", fires, [15]), (".", pits, [16, 17])):
        for x0, x1 in spans:
            for y in ys:
                part[y][x0:x1 + 1] = chars * (x1 - x0 + 1)
    for y in range(18):
        rows[y] += part[y]
    col += width


add(6)
rows[15][2] = "S"
for name in ORDER:
    if name == "checkpoint":
        add(8)
        rows[15][col - 5] = "C"
        continue
    width, solids, spikes, pits, fires, actor = S[name]
    sections.append({"id": name, "col": col})
    if actor:
        actors.append({"id": name, "x": col + 10, "y": 15})
    add(width, solids, spikes, pits, fires)
add(16)
rows[15][col - 5] = "G"

with open("stages/stage_21.json", "w") as f:
    json.dump({"name": "長い旅路", "minigame": "", "rows": ["".join(r) for r in rows], "actors": actors},
              f, ensure_ascii=False, indent=2)
with open("tests/play/stage21_sections.json", "w") as f:
    json.dump(sections, f)
print("columns", col, "characters", len(actors), "seconds if running straight", round(col * 40 / 220))
