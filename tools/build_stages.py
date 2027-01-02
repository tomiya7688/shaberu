#!/usr/bin/env python3
"""Builds every stage: the opening kept in tools/stage_bases/ (stages 1-20), then sections with gimmick
characters and checkpoints. Also writes the section list the auto-play follows. Run from the repository root."""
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

# The other characters: plain floor, wide enough for the character's auto-play script.
# Timed effects need the room to run out before the next section.
PLAIN_WIDTH = {"balloon_pig": 26, "seesaw_man": 26, "cannon_penguin": 36, "slow_turtle": 30, "ferry_whale": 40,
    "sleepy_donkey": 40, "hanging_bat": 30, "rolling_armadillo": 32, "stacked_daruma": 24, "freeze_goldfish": 26,
    "shy_hedgehog": 24, "choir_frog": 28, "sleeping_sumo": 24, "contrary_monkey": 22, "shadow_clone": 28,
    "marching_duck": 30, "digging_mole": 28, "strong_ant": 30, "hungry_goat": 24, "thief_cat": 28,
    "pushy_rooster": 28, "shy_ghost": 24, "hasty_clock": 68, "swap_witch": 48, "rain_maker": 26,
    "electric_eel": 28, "signal_robot": 24, "conductor": 30, "lying_sign": 22}
for n, w in PLAIN_WIDTH.items():
    if n not in S:
        S[n] = (w, [], [], [], [], True)
S["spring_frog_plain"] = (24, [], [], [], [], True)
S["bridge_snake"] = (24, [], [], [(10, 14)], [], True)
S["gravity_clown"] = (50, [(0, 49, 10, 10)], [], [], [], True)

CATEGORIES = [
    ["spring_frog", "balloon_pig", "sneeze_elephant", "seesaw_man", "cannon_penguin"],
    ["slow_turtle", "ferry_whale", "sleepy_donkey", "hanging_bat", "rolling_armadillo"],
    ["ladder_giraffe", "stacked_daruma", "bridge_snake", "freeze_goldfish", "shy_hedgehog"],
    ["sleeping_dog", "shy_flower", "choir_frog", "big_ear_owl", "sleeping_sumo"],
    ["mimic_parrot", "contrary_monkey", "shadow_clone", "marching_duck", "daruma_watcher"],
    ["charging_boar", "digging_mole", "strong_ant", "hungry_goat", "fire_octopus"],
    ["thief_cat", "lost_chick", "pushy_rooster", "shy_ghost", "tag_boy"],
    ["shrink_doctor", "gravity_clown", "hasty_clock", "heavy_jizo", "swap_witch"],
    ["fan_lady", "rain_maker", "electric_eel", "signal_robot", "conductor"],
    ["toll_keeper", "mail_pigeon", "lying_sign", "photographer", "giant_catfish"],
]
# One from each category in turn, so every stage mixes kinds and all 50 appear over and over.
POOL = [c[i] for i in range(5) for c in CATEGORIES]
PLAIN = ["jumps", "blocks", "tunnel"]
STAGE21 = ["jumps", "sleeping_dog", "shy_flower", "daruma_watcher", "blocks", "lost_chick",
    "checkpoint", "slow_turtle", "spring_frog", "sneeze_elephant", "big_ear_owl", "tunnel", "fan_lady",
    "checkpoint", "charging_boar", "ladder_giraffe", "mimic_parrot", "shrink_doctor", "toll_keeper",
    "checkpoint", "mail_pigeon", "giant_catfish", "heavy_jizo", "photographer", "tag_boy", "fire_octopus"]
MIN_COLS = 430
NAMES = {21: "長い旅路", 22: "どうぶつ便", 23: "からくり屋敷"}
next_pick = 0


def build(no):
    global next_pick
    base = None
    if no <= 20:
        with open("tools/stage_bases/stage_%02d.json" % no) as f:
            base = json.load(f)
    rows = [list(r.replace("G", ".")) for r in base["rows"]] if base else [[] for _ in range(18)]
    actors, sections = [], []

    def add(width, solids=(), spikes=(), pits=(), fires=()):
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

    def checkpoint():
        add(8)
        rows[15][len(rows[0]) - 5] = "C"

    def section(name):
        width, solids, spikes, pits, fires, actor = S[name]
        col = len(rows[0])
        sections.append({"id": name, "col": col})
        if actor:
            actors.append({"id": name, "x": col + 10, "y": 15})
        add(width, solids, spikes, pits, fires)

    if base:
        checkpoint()
    else:
        add(6)
        rows[15][2] = "S"
    if no == 21:
        for name in STAGE21:
            checkpoint() if name == "checkpoint" else section(name)
    else:
        n = 0
        while len(rows[0]) < MIN_COLS:
            if n and n % 4 == 0:
                checkpoint()
            if n % 5 == 2:
                section(PLAIN[(no + n) % 3])
            else:
                section(POOL[next_pick % len(POOL)])
                next_pick += 1
            n += 1
    add(16)
    rows[15][len(rows[0]) - 5] = "G"
    name = base["name"] if base else NAMES[no]
    with open("stages/stage_%02d.json" % no, "w") as f:
        json.dump({"name": name, "minigame": base["minigame"] if base else "",
                   "rows": ["".join(r) for r in rows], "actors": actors}, f, ensure_ascii=False, indent=2)
    return len(rows[0]), sections


listing, widths = {}, []
for no in range(1, 24):
    width, listing[str(no)] = build(no)
    widths.append(width)
with open("tests/play/stage_sections.json", "w") as f:
    json.dump(listing, f)
used = {s["id"] for v in listing.values() for s in v}
print("columns", min(widths), "-", max(widths), "characters used", len(used - set(PLAIN)))
