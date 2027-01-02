#!/usr/bin/env python3
"""Assemble the Toaplan V1 Pocket release package (no ROMs).

Usage:
    package.py --rbf pocket.rbf --icon icon.bin \
        --platform-image toaplan1.bin --out toaplan1-pocket-v0.1.0.zip

The bitstream comes from CI (syn/output_files/pocket.rbf). APF wants
an RBF_R: the same bitstream with the bits of every byte reversed --
a plain rename of the Quartus .rbf gives "Error in framework - RS:
BRIDGE not responding" on hardware (2026-12-24). The icon is
Syl's signature icon.bin, shared by his other cores. One core,
several games (Syl, 2026-12-24: core renamed Toaplan V1, platform
toaplan1, folder syltendo.Toaplan V1): each instance JSON carries
its game id in MOD bits 7:4 (see truxton_adapter.v; Demon's
World is id 8, MOD 0x8080). Assembled ROMs (truxton.rom
2,113,536 bytes, outzone.rom, outzoneh.rom, hellfire.rom,
hellfire1.rom, zerowing.rom and zerowing1.rom 2,129,920
bytes each, fireshrk.rom and its
alternatives 2,654,208 bytes each, demonwld*.rom 2,134,016
bytes each including the TMS32010 DSP ROM, built from the
user's own zips with the bundled MRAs) belong in
Assets/toaplan1/common/ on the card;
never shipped in this zip.
"""
import argparse
import json
import re
import sys
import xml.etree.ElementTree as ET
import zipfile

PLATFORM = "toaplan1"
CORE = "syltendo.Toaplan V1"
VERSION = "0.2.0"
DATE = "2026-12-31"


def dumps(obj):
    return json.dumps(obj, separators=(",", ":"), ensure_ascii=False)


def dip(name, var_id, mask, options, default):
    return {
        "name": name, "id": var_id, "type": "list", "enabled": True,
        "persist": True, "address": "0xfa000000",
        "mask": hex((~mask) & 0xFFFFFFFF),
        "defaultval": default, "value": options[default][1],
        "options": [{"name": n, "value": hex(v)} for n, v in options],
    }


def coinage(coin_a, coin_b):
    """Coin A + Coin B merged into one Coinage list (Syl,
    2026-12-27, every game and alternative that had the two
    entries; Same! Same! Same! (1P, Checkpoints) has no coin DIPs at all
    and is unchanged). One choice drives both coin slots at
    the same step of their own tables, so the composed DIP
    byte is identical to selecting that step in both old
    entries, default included -- including the games whose
    Coin B table is more generous than Coin A (factory
    A 1/1, B 1/2), where the label shows both prices.
    Menu order (Syl, 2026-12-29): Free Play very first
    where it exists (no Toaplan V1 game has it), then
    grouped by coin count -- 1 Coin first, then 2 Coins --
    credits ascending within each group, slot B as
    tie-break. The default choice follows its
    value (factory step, value 0); only its index moves.
    Saved Settings store the option index, so install
    needs the index remap in the coinage-order candidate
    manifest. Only the seven simple-table versions keep
    this setting: the twelve explicit A/B versions
    (Fire Shark family except Same! 1P, Hellfire x2,
    Vimana x2, Rally Bike, Demon's World Sets 3-5) lost
    it the same day (Syl: the two slots price different
    coin denominations, so the coupled list is not a
    price a player can read on Pocket); their coin DIP
    bits 7:4 are forced to the factory A 1 coin /
    B 2 credits (value 0) by the Service Mode mask.
    The merged entry reuses Coin A's id 1, so a saved Coin A
    choice migrates and now drives both slots; a different
    saved Coin B price (id 2, retired) is ignored and must
    be re-chosen once as Coinage if it mattered. The MRAs
    keep Coin A and Coin B as separate DIP entries, like
    the Orientation and Service merges before it."""
    def short(label):
        return (label.replace(" Coins/", "/")
                     .replace(" Coin/", "/")
                     .replace(" Credits", "")
                     .replace(" Credit", ""))
    def ratio(label):
        m = re.fullmatch(r"(\d+) Coins?/(\d+) Credits?", label)
        if not m:
            sys.exit(f"unparsable coinage label: {label}")
        return int(m.group(1)), int(m.group(2)) / int(m.group(1))
    rows = []
    for i, ((label_a, value_a), (label_b, value_b)) in \
            enumerate(zip(coin_a, coin_b)):
        label = label_a if label_a == label_b else \
            f"A {short(label_a)}, B {short(label_b)}"
        free = 0 if label == "Free Play" else 1
        rows.append(((free, ratio(label_a), ratio(label_b)),
                     label, value_a | value_b))
    rows.sort(key=lambda r: r[0])
    options = [(label, value) for _, label, value in rows]
    default = [v for _, v in options].index(0)
    return dip("Coinage", 1, 0xF0, options, default)


def check(name, var_id, bit, value_on, default_on):
    return {
        "name": name, "id": var_id, "type": "check", "enabled": True,
        "persist": True, "address": "0xfa000000",
        "mask": hex((~(1 << bit)) & 0xFFFFFFFF),
        "defaultval": 1 if default_on else 0,
        "value": value_on, "value_off": 0 if value_on else (1 << bit),
    }


def auto_bomb():
    """Auto Bomb (Syl, 2026-12-27): persistent status bit 25,
    Off by default, right after Invincibility. A fatal hit
    fires a real bomb from stock instead of killing the
    player; validated on Truxton hardware, then applied to
    Fire Shark, Out Zone and Vimana. Toggling never reboots."""
    return {"name": "Auto Bomb", "id": 25, "type": "check",
            "enabled": True, "persist": True,
            "address": "0xfb000000",
            "mask": hex((~(1 << 25)) & 0xFFFFFFFF),
            "defaultval": 0, "value": 1 << 25, "value_off": 0}


def weapons(smart=False):
    """Weapon Assist (Syl, 2026-12-27): Turbo Shot + Auto Bomb
    merged into one persistent list reusing Turbo's id 13,
    so a saved Turbo choice migrates (its value 1<<13 is
    exactly the Turbo option). Status bit 13 = Turbo,
    bit 25 = Auto Bomb; Off by default. A saved Auto Bomb
    (old id 25) is folded into this list's value at install
    time (see candidate manifest). Vimana keeps the plain
    Auto Bomb check (no Turbo Shot there)."""
    turbo = "Turbo Shot (smart)" if smart else "Turbo Shot"
    both = "Both"
    opts = [("Off", 0), (turbo, 1 << 13),
            ("Auto Bomb", 1 << 25),
            (both, (1 << 13) | (1 << 25))]
    return {"name": "Weapon Assist", "id": 13, "type": "list",
            "enabled": True, "persist": True,
            "address": "0xfb000000",
            "mask": hex((~((1 << 13) | (1 << 25))) & 0xFFFFFFFF),
            "defaultval": 0, "value": 0,
            "options": [{"name": n, "value": hex(v)}
                        for n, v in opts]}


def two_p_controls():
    """2P Controls (Syl hardware, 2026-12-29, Rally Bike):
    Shared (default) / Dual, persistent status bit 27.
    Rally Bike is alternating two-player and the program
    ORs both player ports in Upright, so both docked pads
    drove each player; the core gates the inactive pad by
    the snooped turn bit (hdl/rallybike_2p.v) instead of
    Cocktail, which would flip the picture on player 2's
    turn. Shared gates pad 2 always (handheld / pad 1
    controls both turns), Dual lets each pad drive only
    its own player. Coin/Start always pass, Service Mode
    bypasses the gate, changing it applies live."""
    opts = [("Shared", 0), ("Dual", 1 << 27)]
    return {"name": "2P Controls", "id": 27, "type": "list",
            "enabled": True, "persist": True,
            "address": "0xfb000000",
            "mask": hex((~(1 << 27)) & 0xFFFFFFFF),
            "defaultval": 0, "value": 0,
            "options": [{"name": n, "value": hex(v)}
                        for n, v in opts]}


def two_p_controls():
    """2P Controls (Syl hardware, 2026-12-29, Rally Bike):
    Shared (default) / Dual, persistent status bit 27.
    Rally Bike is alternating two-player and the program
    ORs both player ports in Upright, so both docked pads
    drove each player; the core gates the inactive pad by
    the snooped turn bit (hdl/rallybike_2p.v) instead of
    Cocktail, which would flip the picture on player 2's
    turn. Shared gates pad 2 always (handheld / pad 1
    controls both turns), Dual lets each pad drive only
    its own player. Coin/Start always pass, Service Mode
    bypasses the gate, changing it applies live."""
    opts = [("Shared", 0), ("Dual", 1 << 27)]
    return {"name": "2P Controls", "id": 27, "type": "list",
            "enabled": True, "persist": True,
            "address": "0xfb000000",
            "mask": hex((~(1 << 27)) & 0xFFFFFFFF),
            "defaultval": 0, "value": 0,
            "options": [{"name": n, "value": hex(v)}
                        for n, v in opts]}



def orientation():
    """Orientation (Syl, 2026-12-27): Flip Screen + Rotate
    screen merged everywhere vertical, like Truxton. Status
    bit 2 rotate, bit 23 flip, id 0 kept so saved Rotate
    migrates to Upright/TATE; saved Flip (old id 9) is
    folded in at install. DIP Flip bit covered by the
    Service Mode masks, forced 0 towards the game."""
    # Labels in degrees (Syl, 2026-12-27): 0 = old Upright
    # (scaler rotation 270 makes the CCW-native raster
    # upright), 90 CW = old TATE (no scaler rotation, image
    # top points right), 90 CCW = old TATE flipped (render
    # flipped 180, top points left), 180 = old Upright
    # flipped. Values unchanged, so saved choices migrate
    # by raw value; default stays 0 degrees (value 4).
    opts = [("0°", 4), ("90° CW", 0),
            ("90° CCW", 1 << 23), ("180°", (1 << 23) | 4)]
    return {"name": "Orientation", "id": 0, "type": "list",
            "enabled": True, "persist": True,
            "address": "0xfb000000",
            "mask": hex((~((1 << 23) | 4)) & 0xFFFFFFFF),
            "defaultval": 0, "value": 4,
            "options": [{"name": n, "value": hex(v)}
                        for n, v in opts]}


def status_list(name, var_id, shift, options, hi_bit=None):
    """Non-persistent list on free status-word bits (0xfb000000).

    Free status bits never reset via PocketOS, so the HDL
    watches this field and reboots the game itself on a change
    (truxton_reset, Syl 2026-12-25: changing Stage alone must
    not appear to do nothing). Like Salamander's Start
    Stage/Loop it resets to the first option at every launch
    (persist False). Fire Shark's ten stages overflow the
    shared 3-bit stage field (bits 16:14), so hi_bit puts
    stage bit 3 on free status bit 24 (Syl, 2026-12-26);
    the HDL gates that bit with pcb == 5 everywhere it is
    read, so the leaked 1 on games whose presets do not
    cover bit 24 cannot trigger a reset there.
    """
    mask = ((1 << 3) - 1) << shift if len(options) > 4 else \
        ((1 << 2) - 1) << shift
    if hi_bit is not None:
        mask |= 1 << hi_bit
    def value(i):
        v = (i & 7) << shift if hi_bit is not None else i << shift
        if hi_bit is not None and i >= 8:
            v |= 1 << hi_bit
        return hex(v)
    return {
        "name": name, "id": var_id, "type": "list", "enabled": True,
        "persist": False, "address": "0xfb000000",
        "mask": hex((~mask) & 0xFFFFFFFF),
        "defaultval": 0, "value": 0,
        "options": [{"name": n, "value": value(i)}
                    for i, n in enumerate(options)],
    }


def validate_interact_preset(preset, expected_order, composed,
                             rotate_default=4, turbo=True,
                             merged_orientation=False):
    """Guard Syl's standing settings rules before packaging.

    No grey/disabled "Default" entry at the bottom of the settings
    (2026-12-24, every core he develops). Removing it is only safe
    because every DIP bit the core consumes (0-23: DSWA, DSWB,
    TJUMP) is covered by a real variable below -- PocketOS composes
    the DIP word starting from all ones, so an uncovered used bit
    would leak 1 (the DIP Display boot screen, 2026-12-24). The
    unused upper byte (bits 24-31) is ignored by the core. Also pin
    the orientation defaults Syl verified on hardware: vertical
    games carry the merged Orientation list, 0 degrees by default.
    A horizontal game (rotate_default=None: Hellfire, Zero Wing,
    Demon's World) gets neither Rotate screen nor Flip Screen
    (Flip removed 2026-12-28, normal forced): the scaler-rotation
    status bit only acts when MOD bit 0 marks the game vertical
    (jtframe_pocket_base video_sel), so Rotate would be a dead
    toggle there, and the DIP Flip bit (DSWA bit 1) is covered by
    the Service Mode mask, forced 0 in both states.
    """
    variables = preset["interact"]["variables"]
    for var in variables:
        if not var.get("enabled", True) or var["name"] == "Default":
            sys.exit(f"grey/disabled settings entry not allowed: "
                     f"{var['name']}")
        if var["type"] == "list":
            names = [opt["name"] for opt in var["options"]]
            if len(names) != len(set(names)):
                sys.exit(f"duplicate option names in {var['name']}: "
                         f"{names}")
    # Difficulty options easiest to hardest top to bottom,
    # base difficulty labelled "(default)" (Syl, 2026-12-25).
    diff = [v for v in variables if v["name"] == "Difficulty"]
    if diff:
        names = [o["name"] for o in diff[0]["options"]]
        marked = [n for n in names if n.endswith(" (default)")]
        if len(marked) != 1 or \
                names[diff[0]["defaultval"]] != marked[0]:
            sys.exit(f"Difficulty must label its default option: "
                     f"{names}")
        # Uniform labels, no rank letters (Syl, 2026-12-25).
        if names != ["Easy", "Normal (default)", "Hard",
                     "Very Hard"]:
            sys.exit(f"Difficulty labels must be uniform: {names}")
        ranks = []
        for n in names:
            low = n.lower()
            ranks.append(0 if "easy" in low else
                         1 if ("normal" in low or "medium" in low)
                         else 3 if ("very hard" in low or
                                    "more difficult" in low or
                                    "hardest" in low) else 2)
        if ranks != sorted(ranks):
            sys.exit(f"Difficulty options must run easiest to "
                     f"hardest: {names}")
    # Uniform Invincibility label (Syl, 2026-12-25): the DSWB
    # bit 14 debug switch is No Hit / No Death Mode /
    # No Death/Stop Mode / Invulnerability depending on the
    # source, same function everywhere.
    for var in variables:
        if "Territory" in var["name"]:
            sys.exit(f"Region label must be uniform: {var['name']}")
        for opt in var.get("options", []):
            if opt["name"] in ("USA-0", "USA-1"):
                sys.exit(f"Region option must be descriptive: "
                         f"{opt['name']}")
        if var["name"] in ("No Hit", "No Death Mode",
                           "No Death/Stop Mode", "Invulnerability"):
            sys.exit(f"Invincibility label must be uniform: "
                     f"{var['name']}")
    # Region order Japan, USA, Europe, other variants after
    # (Syl, 2026-12-27). Compound Demon's World labels rank
    # Japan/* first, US/* next, World/* last; plain USA
    # variants such as USA (Romstar) rank after Europe.
    for var in variables:
        if var["name"] == "Region":
            names = [o["name"] for o in var["options"]]
            first_usa_variant = next(
                (n for n in names if n.startswith("USA (")), None)
            def region_rank(name):
                if name == "Japan" or name.startswith("Japan/"):
                    return 0
                if name == "USA" or name.startswith("US/"):
                    return 1
                # Rally Bike's USA (Taito America) is its USA
                # entry (no plain USA); USA (Romstar) beside a
                # plain USA is a later variant.
                if name == first_usa_variant and "USA" not in names:
                    return 1
                if name == "Europe":
                    return 2
                return 3
            ranks = [region_rank(o["name"])
                     for o in var["options"]]
            if ranks != sorted(ranks):
                sys.exit(f"Region options must run Japan, USA, "
                         f"Europe, variants after: "
                         f"{[o['name'] for o in var['options']]}")
    # Bonus Life order (Syl, 2026-12-27, strict numeric
    # refinement 2026-12-28): first threshold ascending;
    # at an equal first threshold the finite / Only choice
    # precedes the repeating one; None very last. Values
    # and the default choice are the arcade ones; only the
    # menu order (and the default index where the list
    # moved) differs from the DIP bit order the MRAs keep.
    # Saved Settings store the option index, so moved
    # presets need the install-time index remaps in the
    # candidate manifests (2026-12-27: 0<->1 on eight
    # presets; 2026-12-28: Out Zone / Harder 1<->2).
    for var in variables:
        if var["name"] == "Bonus Life":
            names = [o["name"] for o in var["options"]]
            if names not in (
                    ["50k 200k 150k+", "70k 270k 200k+",
                     "100k Only", "None"],          # Truxton
                    ["200k and 500k", "300k Only",
                     "Every 300k", "None"],          # Out Zone
                    ["70k 270k 200k+", "100k 350k 250k+",
                     "100k Only", "200k Only"],     # Hellfire
                    ["200k 700k 500k+", "500k 1500k 1000k+",
                     "500k Only", "None"],          # Zero Wing
                    ["30K, every 100K", "50K and 100K",
                     "100K Only", "None"],          # Demon's World
                    ["50k/150k", "70k/200k", "100k",
                     "None"],                       # Fire Shark
                    ["70k/200k", "100k/250k", "100k Only",
                     "200k Only"]):                 # Vimana
                sys.exit(f"Bonus Life options must run first "
                         f"threshold ascending, finite/Only "
                         f"before repeating at an equal "
                         f"threshold, None last: {names}")
            if var["id"] != 4 or not var["persist"] or \
                    var["address"] != "0xfa000000" or \
                    int(var["mask"], 16) != (~0xC00) & 0xFFFFFFFF or \
                    sorted(int(o["value"], 16)
                           for o in var["options"]) != \
                    [0, 0x400, 0x800, 0xC00] or \
                    int(var["options"][var["defaultval"]]
                        ["value"], 16) != 0 or var["value"] != 0:
                sys.exit("Bonus Life must be the persistent "
                         "id-4 DIP list, values 0/400/800/C00, "
                         "default value 0")
    for var in variables:
        if var["type"] == "check" and "value_off" not in var:
            sys.exit(f"check {var['name']} missing value_off key")
    by_name = {var["name"]: var for var in variables}
    # Coinage merge (Syl, 2026-12-27): no game keeps separate
    # Coin A / Coin B entries; the merged list reuses Coin
    # A's id 1 (saved Coin A migrates, Coin B id 2 retired)
    # and covers both DIP fields (mask 0xF0). Order (Syl,
    # 2026-12-28): Free Play very first where it exists
    # (nowhere in Toaplan V1), then credits-per-coin ratio
    # ascending, slot A then slot B. The default follows
    # its factory value 0, so the composed default word
    # below is unchanged; only the default index moved
    # (simple list 0 -> 1). The twelve explicit A/B
    # versions lost the setting entirely the same day
    # (Syl): the coupled A/B list is operator pricing for
    # two coin denominations, not a readable price on
    # Pocket, so the factory A 1 coin / B 2 credits
    # (bits 7:4 = 0) is forced by the Service Mode mask,
    # like Cabinet/Flip before it; a saved Coinage entry
    # (id 1) on those versions is dropped at install.
    # Same! (1P) has no coin DIPs and no Coinage either.
    # Cabinet removed everywhere (Syl, 2026-12-27): Truxton,
    # Rally Bike, Hellfire 1P, Same! 1P and Zero Wing 1P had
    # a Cabinet list; the Upright bit is now forced by the
    # Service Mode mask/values of those presets (and, on
    # Truxton/Same! 1P, the Flip/unused bits its mask also
    # covered). A saved Cabinet entry (id 8) is dropped at
    # install (migrate-settings.py); MRAs keep the DIP.
    if "Cabinet" in by_name:
        sys.exit("Cabinet setting removed; Upright is forced")
    # Flip Screen removed everywhere: merged into Orientation
    # on the vertical games (2026-12-27) and dropped, normal
    # forced, on the nine horizontal versions (Demon's World
    # Sets 1-5, Hellfire 2P/1P, Zero Wing 2P/1P, 2026-12-28).
    # Its DIP-bit coverage moved to each Service Mode mask
    # (Demon's World already covered it), values carrying
    # bit 1 = 0 in every state, so the composed DIP word is
    # the old Flip OFF word. A saved Flip entry (id 9) is
    # dropped at install (migrate-settings.py); MRAs keep
    # the DIP definition, like Cabinet.
    if "Flip Screen" in by_name:
        sys.exit("Flip Screen setting removed; normal is forced")
    if "Coin A" in by_name or "Coin B" in by_name:
        sys.exit("Coin A and Coin B must be merged into Coinage")
    if "Coinage" in by_name:
        coin = by_name["Coinage"]
        if (coin["id"] != 1 or not coin["persist"]
                or coin["address"] != "0xfa000000"
                or int(coin["mask"], 16) != (~0xF0) & 0xFFFFFFFF
                or [o["name"] for o in coin["options"]] !=
                    ["1 Coin/1 Credit", "1 Coin/2 Credits",
                     "2 Coins/1 Credit", "2 Coins/3 Credits"]
                or sorted(int(o["value"], 16)
                          for o in coin["options"]) !=
                [0, 0x50, 0xA0, 0xF0]
                or int(coin["options"][coin["defaultval"]]
                       ["value"], 16) != 0
                or coin["value"] != 0
                or any(len(o["name"]) > 23
                       for o in coin["options"])):
            sys.exit("Coinage must be the persistent id-1 DIP "
                     "list covering bits 7:4, grouped by coin "
                     "count, default value 0")
    else:
        # No Coinage entry (the twelve A/B versions, Same!
        # 1P): the coin DIP bits 7:4 must stay covered and
        # forced to the factory value 0 in every state, so
        # the all-ones composition cannot leak the dearest
        # A/B step (0xF0) and no saved choice can revive it.
        covering = [v for v in variables
                    if v["address"] == "0xfa000000"
                    and not (int(v["mask"], 16) & 0xF0)]
        if not covering:
            sys.exit("a DIP mask must cover the coin bits "
                     "7:4 when Coinage is removed")
        for var in covering:
            values = ([int(o["value"], 16)
                       for o in var["options"]]
                      if var["type"] == "list" else
                      [var["value"], var["value_off"]])
            if any(value & 0xF0 for value in values):
                sys.exit(f"{var['name']} must force the coin "
                         f"bits 7:4 to factory 0")
    # Weapon Assist (Syl, 2026-12-27): Turbo+Auto Bomb merged
    # list id 13 on Truxton/Fire Shark/Out Zone; Vimana
    # keeps plain Auto Bomb check id 25 after Invincibility.
    if "Weapon Assist" in by_name:
        w = by_name["Weapon Assist"]
        names = [o["name"] for o in w["options"]]
        if names not in (["Off", "Turbo Shot", "Auto Bomb",
                          "Both"],
                         ["Off", "Turbo Shot (smart)", "Auto Bomb",
                          "Both"]) or \
                w["id"] != 13 or w["address"] != "0xfb000000" or \
                w["defaultval"] != 0 or w["value"] != 0 or \
                not w["persist"] or \
                int(w["mask"], 16) != (~((1 << 13) | (1 << 25))) & 0xFFFFFFFF or \
                [int(o["value"], 16) for o in w["options"]] != \
                [0, 1 << 13, 1 << 25, (1 << 13) | (1 << 25)] or \
                "Turbo Shot" in by_name or \
                "Turbo Shot (smart)" in by_name or \
                "Auto Bomb" in by_name:
            sys.exit("Weapon Assist must be the persistent id-13 "
                     "Turbo+Auto Bomb list, Off default")
    if "Auto Bomb" in by_name:
        bomb = by_name["Auto Bomb"]
        if (bomb["id"] != 25 or bomb["address"] != "0xfb000000"
                or bomb["defaultval"] != 0
                or bomb["value"] != (1 << 25)
                or bomb["value_off"] != 0 or not bomb["persist"]):
            sys.exit("Auto Bomb must be a persistent "
                     "status-bit-25 check, Off by default")
    # 2P Controls (Syl hardware, 2026-12-29, Rally Bike):
    # Shared default then Dual, persistent status bit 27,
    # never plain "Controls" (PocketOS section name).
    if "2P Controls" in by_name:
        c = by_name["2P Controls"]
        if ([o["name"] for o in c["options"]] !=
                ["Shared", "Dual"] or
                c["id"] != 27 or c["address"] != "0xfb000000" or
                c["defaultval"] != 0 or c["value"] != 0 or
                not c["persist"] or
                int(c["mask"], 16) != (~(1 << 27)) & 0xFFFFFFFF or
                [int(o["value"], 16) for o in c["options"]] !=
                [0, 1 << 27]):
            sys.exit("2P Controls must be the persistent "
                     "id-27 Shared/Dual status list, "
                     "Shared default")
    # Menu order Syl approved 2026-12-24: gameplay first, Region
    # right after Demo Sounds, display group lower, service
    # entries last. Variable ids are unchanged per game so saved
    # settings survive reorders and the Toaplan V1 rename.
    actual_order = [var["name"] for var in variables]
    if actual_order != expected_order:
        sys.exit(f"settings menu order must be {expected_order}, "
                 f"got {actual_order}")
    if merged_orientation:
        # Vertical games (Syl, 2026-12-27): Flip + Rotate
        # screen merged into one Orientation list on the
        # status word (bit 2 rotate, bit 23 flip) to free a menu
        # slot for Weapon at the APF maximum. The four
        # choices must reproduce the four old Flip/Rotate
        # combinations, Upright (Rotate ON, Flip OFF) by
        # default, and the DIP Flip bit must stay covered
        # (Service Mode mask) so it cannot leak 1.
        if "Flip Screen" in by_name or \
                "Rotate screen" in by_name:
            sys.exit("merged Orientation replaces Flip Screen "
                     "and Rotate screen")
        orient = by_name["Orientation"]
        names = [o["name"] for o in orient["options"]]
        values = [int(o["value"], 16)
                  for o in orient["options"]]
        if names != ["0°", "90° CW", "90° CCW", "180°"] or \
                values != [4, 0, 1 << 23, (1 << 23) | 4] or \
                orient["address"] != "0xfb000000" or \
                orient["defaultval"] != 0 or \
                orient["value"] != 4 or \
                not orient["persist"] or \
                int(orient["mask"], 16) != \
                (~((1 << 23) | 4)) & 0xFFFFFFFF:
            sys.exit("Orientation must be the persistent "
                     "status bits 23+2 list, 0 degrees default")
        if not any(v["address"] == "0xfa000000" and
                   not (int(v["mask"], 16) & 0b10)
                   for v in variables):
            sys.exit("a DIP mask must cover the Flip bit "
                     "on merged-Orientation games")
    elif rotate_default is None:
        if "Rotate screen" in by_name:
            sys.exit("horizontal game must not carry a dead "
                     "Rotate screen entry")
        # Flip Screen removed (2026-12-28): the DIP Flip bit
        # must stay covered, and every variable covering it
        # must force it to normal (0) in every state/option,
        # so no all-ones leak and no saved choice can flip.
        covering = [v for v in variables
                    if v["address"] == "0xfa000000"
                    and not (int(v["mask"], 16) & 0b10)]
        if not covering:
            sys.exit("a DIP mask must cover the Flip bit "
                     "on horizontal games")
        for var in covering:
            values = ([int(o["value"], 16)
                       for o in var["options"]]
                      if var["type"] == "list" else
                      [var["value"], var["value_off"]])
            if any(value & 0b10 for value in values):
                sys.exit(f"{var['name']} must force the Flip "
                         f"bit to normal (0)")
    else:
        sys.exit("separate Rotate/Flip entries are retired; "
                 "use merged Orientation or rotate_default=None")
    # Fire Shark and Truxton carry the smart variant (suspended
    # while the red flamethrower / blue homing weapon is
    # equipped, Syl 2026-12-25); same id, address and
    # persistence either way.
    # Demon's World carries no Turbo Shot (Syl, 2026-12-25):
    # the PCB has a native Rapid Shot button, so the setting
    # was redundant. Its preset simply omits the variable and
    # the HDL gates status bit 13 off on pcb 8, since the bit
    # leaks 1 from PocketOS composition when uncovered.
    turbo = by_name.get("Turbo Shot") or by_name.get(
        "Turbo Shot (smart)")
    if turbo is not None and (
            turbo["address"] != "0xfb000000"
            or turbo["defaultval"] != 0
            or turbo["value"] != (1 << 13)
            or turbo["value_off"] != 0
            or not turbo["persist"]):
        sys.exit("Turbo Shot must be a persistent status-bit-13 "
                 "check, Off by default")
    # Fire Shark Region Notice (Syl, 2026-12-30): Off by
    # default on every version that carries it (main,
    # Same! 2P, Korea easier/harder; Same! 1P has none),
    # persistent id 8, still switchable back On.
    if "Region Notice" in by_name:
        notice = by_name["Region Notice"]
        if (notice["id"] != 8 or not notice["persist"]
                or notice["address"] != "0xfa000000"
                or notice["defaultval"] != 0
                or notice["value"] != 0):
            sys.exit("Region Notice must be the persistent "
                     "id-8 check, Off by default")
    # Zero Wing Disable Red Flash (Syl, 2026-12-25): persistent
    # status-bit-19 check, Off by default (original red kill
    # flash). Only the two Zero Wing presets carry it; on the
    # other games the bit leaks 1 from PocketOS composition and
    # is inert (the HDL filter gates on pcb 0).
    if "Disable Red Flash" in by_name:
        flash = by_name["Disable Red Flash"]
        if (flash["address"] != "0xfb000000"
                or flash["defaultval"] != 0
                or flash["value"] != (1 << 19)
                or flash["value_off"] != 0
                or not flash["persist"]):
            sys.exit("Disable Red Flash must be a persistent "
                     "status-bit-19 check, Off by default")
    # Start Stage / Start Loop (Truxton Syl 2026-12-25, Zero
    # Wing, Hellfire, Out Zone, Fire Shark, Vimana and
    # Demon's World 2026-12-26): status bits 16:14 / 18:17
    # (Fire Shark and Demon's World stage bit 3 on bit 24,
    # ten stages; Demon's World has no Start Loop -- no loop
    # word or rank progression in its program),
    # non-persistent, Stage 1 / Loop 1 by default. Stage
    # names are exact and within the 23-character APF
    # list-option limit.
    if "Start Stage" in by_name:
        stage = by_name["Start Stage"]
        loop = by_name.get("Start Loop")
        stage_names = [o["name"] for o in stage["options"]]
        if stage_names not in (
                ["1 Blue, Yellow, Red", "2 Orchid and Purple",
                 "3 Poison Asteroid", "4 Galaxy Pool",
                 "5 Magman Asteroid"],
                ["1 Natols", "2 Legrous", "3 Pleades",
                 "4 Aquese", "5 Submarine Tunnel",
                 "6 Barricade Zone", "7 Bellon",
                 "8 Gerbarra"],
                ["1 Hoggr", "2 Qat", "3 Syrinx", "4 Lodur",
                 "5 Urd", "6 Pholus"],
                # Out Zone: seven stages, no established
                # stage names (Shmups Wiki lists Stage 1-7
                # only), so plain numbers.
                ["1", "2", "3", "4", "5", "6", "7"],
                # Fire Shark: ten stages, Operation A-J
                # (Toaplan Wiki stage list).
                ["1 Operation A", "2 Operation B",
                 "3 Operation C", "4 Operation D",
                 "5 Operation E", "6 Operation F",
                 "7 Operation G", "8 Operation H",
                 "9 Operation I", "10 Operation J"],
                # Vimana: six stages, no established stage
                # names, plain numbers.
                ["1", "2", "3", "4", "5", "6"],
                # Demon's World: ten stages, no established
                # stage names, plain numbers.
                ["1", "2", "3", "4", "5", "6", "7", "8",
                 "9", "10"]):
            sys.exit(f"Start Stage names must be exact: "
                     f"{stage_names}")
        # Fire Shark (10 stages) encodes stage bit 3 on free
        # status bit 24; every sibling stays in bits 16:14.
        if len(stage_names) == 10:
            exp_values = [((i & 7) << 14) | ((i >> 3) << 24)
                          for i in range(10)]
            exp_mask = hex((~((7 << 14) | (1 << 24))) & 0xFFFFFFFF)
        else:
            exp_values = [i << 14 for i in range(len(stage_names))]
            exp_mask = hex((~(7 << 14)) & 0xFFFFFFFF)
        if (stage["address"] != "0xfb000000" or stage["persist"]
                or stage["defaultval"] != 0
                or stage["mask"] != exp_mask
                or any(len(n) > 23 for n in stage_names)
                or [int(o["value"], 16) for o in stage["options"]] !=
                exp_values):
            sys.exit("Start Stage must be a non-persistent status "
                     "bits 16:14 list (Fire Shark bit 3 on bit "
                     "24), default Stage 1")
        if loop is not None and \
                (loop["address"] != "0xfb000000" or loop["persist"]
                or loop["defaultval"] != 0
                or [o["name"] for o in loop["options"]] !=
                ["1", "2", "3"]
                or [int(o["value"], 16) for o in loop["options"]] !=
                [i << 17 for i in range(3)]):
            sys.exit("Start Loop must be a non-persistent status "
                     "bits 18:17 list 1-3, default 1")
    if len(variables) > 16:
        sys.exit("APF interact limit is 16 settings")
    # Truxton Invincibility (Syl, 2026-12-25): no dedicated DIP
    # (DSWB bit 6 is DIP Display), so it rides free status bit
    # 20, persistent, Off by default, forcing Test Mode in a
    # real game only, never in the demo (truxton_invincible).
    # The other games' Invincibility
    # is the DSWB bit 14 DIP check at 0xfa000000.
    inv = by_name.get("Invincibility")
    if inv is not None and inv["address"] == "0xfb000000":
        sys.exit("Truxton Invincibility is merged into Hitbox")
    hit = by_name.get("Hitbox")
    if hit is not None:
        if (hit["id"] not in (20, 12, 6) or hit["type"] != "list"
                or hit["address"] != "0xfb000000"
                or not hit["persist"] or hit["defaultval"] != 0
                or hit["value"] != 0
                or [o["name"] for o in hit["options"]] !=
                ["Normal", "Small", "Invincible"]
                or [int(o["value"], 16) for o in hit["options"]] !=
                [0, 1 << 26, 1 << 20]
                or int(hit["mask"], 16) !=
                (~((1 << 20) | (1 << 26))) & 0xFFFFFFFF):
            sys.exit("Hitbox must be the persistent "
                     "Normal/Small/Invincible list, id 20 "
                     "(Truxton), 12 (Fire Shark) or 6 "
                     "(Hellfire/Zero Wing), "
                     "Normal by default")
    # No Ship/Plane Speed menu setting (Syl, 2027-01-02):
    # L/R step the speed live and every launch starts at
    # Original (hdl/toaplan_speed_control.v). The old saved
    # id 28 is an orphan; status bits 29:28 are unread in
    # HDL, so their leaked 1s cannot resurrect a level.
    if ("Ship Speed" in by_name or "Plane Speed" in by_name
            or any(v["id"] == 28 for v in variables)):
        sys.exit("Ship/Plane Speed menu setting must not return; "
                 "speed is L/R only, Original at launch")
    # Weapon Select (Truxton Syl, 2026-12-26, renamed
    # 2026-12-30; Fire Shark added 2026-12-30):
    # non-persistent status bits 22:21 list, Original by
    # default (core touches nothing), then the three
    # weapons by colour and name. Truxton green is the
    # Truxton Beam, blue the Thunder Laser; Fire Shark
    # blue is the Spread Shot, green the Beam, red Fire.
    if "Weapon Select" in by_name:
        weapon = by_name["Weapon Select"]
        names = [o["name"] for o in weapon["options"]]
        if names not in (["Original", "Red - Power Shot",
                     "Green - Truxton Beam",
                     "Blue - Thunder Laser"],
                    ["Original", "Blue - Spread Shot",
                     "Green - Beam",
                     "Red - Fire"]) or \
                any(len(n) > 23 for n in names) or \
                weapon["address"] != "0xfb000000" or \
                weapon["persist"] or \
                weapon["defaultval"] != 0 or \
                [int(o["value"], 16)
                 for o in weapon["options"]] != \
                [i << 21 for i in range(4)]:
            sys.exit("Weapon Select must be the non-persistent status "
                     "bits 22:21 list, Original default")
    if not turbo and ("Turbo Shot" in by_name
                      or "Turbo Shot (smart)" in by_name):
        sys.exit("this game must not carry a Turbo Shot entry")
    covered = 0
    word = 0xFFFFFFFF  # PocketOS composition starts from all ones
    for var in variables:
        if var["address"] != "0xfa000000":
            continue
        mask = int(var["mask"], 16)
        covered |= ~mask & 0xFFFFFFFF
        if var["type"] == "list":
            selected = int(var["options"][var["defaultval"]]["value"], 16)
        else:  # check: defaultval is the on/off state
            selected = var["value"] if var["defaultval"] else var["value_off"]
        word = (word & mask) | selected
    if covered & 0xFFFFFF != 0xFFFFFF:
        sys.exit(f"DIP bits 0-23 not fully covered: {covered:#010x}")
    if word & 0xFFFFFF != composed:
        sys.exit(f"composed DIP defaults must be {composed:#08x}, "
                 f"got {word & 0xFFFFFF:#08x}")


def truxton_preset():
    # DIP layout: DSWA bits 0-7, DSWB bits 8-15, TJUMP bits 16-23.
    # Values and defaults follow MAME's truxton definitions, with the
    # upstream MRA defaults (DSWA=01, DSWB=00, TJUMP=00 = Japan).
    # Orientation is one merged list (Syl, 2026-12-26): status
    # bit 2 rotate + status bit 23 flip. The flip is forced
    # in hardware by the top level (toaplan_orientation,
    # 2026-12-27 TATE-direction fix), not fed into DSWA
    # bit 1, which is held at 0 towards the game. Upright
    # (rotate on, flip off) is the default.
    # Menu order approved by Syl 2026-12-24 (ids unchanged so
    # saved settings survive): gameplay, Region right after Demo
    # Sounds, display group lower, service entries last.
    variables = [
        coinage([("1 Coin/1 Credit", 0x00), ("1 Coin/2 Credits", 0x10), ("2 Coins/1 Credit", 0x20), ("2 Coins/3 Credits", 0x30)],
                [("1 Coin/1 Credit", 0x00), ("1 Coin/2 Credits", 0x40), ("2 Coins/1 Credit", 0x80), ("2 Coins/3 Credits", 0xC0)]),
        dip("Difficulty", 3, 0x300, [("Easy", 0x100), ("Normal (default)", 0x000), ("Hard", 0x200), ("Very Hard", 0x300)], 1),
        # Start Stage / Start Loop (Syl, 2026-12-25): free status
        # bits, non-persistent like Salamander's, right after Turbo
        # Shot. Stage 2-5 start at their stage-music area with the
        # stage music seeded; Loop 2+ also restores the capped
        # rank. Changing Stage/Loop reboots to the original
        # warning and title; the player coins and starts by
        # hand and the chosen stage applies at game start
        # (no injected inputs, Syl 2026-12-27). Attract and
        # continue are untouched
        # (see toaplan_v1.sv substitution block).
        # Stage names given by Syl 2026-12-25, numbered like
        # Salamander's; "1 Blue, Yellow, Red" is exactly the
        # 23-character APF list-option limit.
        status_list("Start Stage", 14, 14,
                    ["1 Blue, Yellow, Red", "2 Orchid and Purple",
                     "3 Poison Asteroid", "4 Galaxy Pool",
                     "5 Magman Asteroid"]),
        status_list("Start Loop", 15, 17, ["1", "2", "3"]),
        # Weapon Assist (Syl, 2026-12-29): sits just above
        # Weapon Select so the two read together.
        # Persistent, Off by default; smart turbo suspends
        # while the blue homing weapon is equipped.
        weapons(smart=True),
        # Weapon Select (Syl, 2026-12-26, renamed
        # 2026-12-30): free status bits 22:21,
        # non-persistent like Start Stage/Loop, right after
        # them so the practice combination reads together.
        # Original (default) touches nothing; a colour
        # switches the weapon live in game exactly like a
        # capsule pickup (power level preserved) and
        # reapplies at every respawn at level 1. Changing it
        # does not reboot. Green is the Truxton Beam, blue
        # the Thunder Laser (official names; the feasibility
        # report has the sources).
        status_list("Weapon Select", 21, 21,
                    ["Original", "Red - Power Shot",
                     "Green - Truxton Beam",
                     "Blue - Thunder Laser"]),
        dip("Lives", 5, 0x3000, [("5", 0x1000), ("4", 0x2000),
                                 ("3 (default)", 0x0000), ("2", 0x3000)], 2),
        # Bonus Life order (Syl, 2026-12-27): recurring
        # thresholds ascending, then Only, then None last;
        # values and the default choice are unchanged, only
        # the option order (default index 0 -> 1) moved.
        dip("Bonus Life", 4, 0xC00,
            [("50k 200k 150k+", 0x400), ("70k 270k 200k+", 0x000),
             ("100k Only", 0x800), ("None", 0xC00)], 1),
        check("Allow Continue", 6, 15, 0, True),
        # Invincibility (Syl, 2026-12-25): Truxton has no
        # dedicated invulnerability DIP (DSWB bit 6 is DIP
        # Display, unlike the other games), so this persistent
        # status-bit-20 check forces the Test Mode switch
        # (DSWA bit 2) in a real game only -- the game's
        # no-death debug -- never at boot and never in the
        # attract demo, where it would enter the service menu
        # (truxton_invincible). Toggling it does not reboot.
        # Same menu slot as the other games' Invincibility,
        # after Bonus Life / Allow Continue.
        # Hitbox (Syl, 2026-12-27): Normal / Small /
        # Invincible in the old Invincibility slot, id 20
        # kept so a saved Invincibility migrates to
        # Invincible at install (migrate-settings.py).
        # Invincible is status bit 20 as before; Small is
        # status bit 26 and shrinks the ship window from
        # 22x23 to 10x11 px at the next life, capsule
        # pickup compensated to the stock window
        # (truxton_hitbox). Menu stays at 15 settings.
        {"name": "Hitbox", "id": 20, "type": "list",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~((1 << 20) | (1 << 26))) & 0xFFFFFFFF),
         "defaultval": 0, "value": 0,
         "options": [{"name": "Normal", "value": hex(0)},
                     {"name": "Small", "value": hex(1 << 26)},
                     {"name": "Invincible",
                      "value": hex(1 << 20)}]},
        # Auto Bomb rides the Weapon Assist list above (merged
        # with Turbo Shot, Syl 2026-12-27).
        check("Demo Sounds", 7, 3, 0, True),
        # Region mask covers the whole TJUMP byte so the unused
        # jumper bits 19-23 are forced to 0 instead of leaking 1.
        # The 3-bit region jumper has eight combinations but only
        # four distinct regions (MAME: Japan 0, USA Romstar 1,
        # Europe 2/3/6/7, USA 4/5); the Pocket list offers each
        # region once, at its canonical jumper value, instead of
        # showing Europe four times and USA twice (Syl, 2026-12-24).
        # The MRA below keeps all eight jumper combinations, as the
        # MRA format cannot express a sparse option list.
        # Region order Japan, USA, Europe, variants after
        # (Syl, 2026-12-27); values/default unchanged.
        dip("Region", 11, 0xFF0000,
            [("Japan", 0x00000), ("USA", 0x40000),
             ("Europe", 0x20000), ("USA (Romstar)", 0x10000)], 0),
        # No Cabinet setting (Syl, 2026-12-27): Upright
        # (DSWA bit 0 = 1) is forced by the Service / DIP
        # Display mask and values below, which also cover
        # DSWA bit 1 (Flip Screen, moved into Orientation,
        # forced 0 towards the game).
        # Orientation (Syl, 2026-12-26): Flip Screen and
        # Rotate screen merged into one list to free the
        # menu slot Weapon needed at the APF maximum of 16.
        # Status bit 2 = rotate (the old Rotate screen, id 0
        # kept so a saved Rotate value still lands on
        # Upright/TATE), status bit 23 = flip (the old Flip
        # Screen DIP, id 9 retired; a saved Flip ON does not
        # migrate, re-choose 180 degrees once). 0 degrees
        # is the old Rotate ON + Flip OFF default; 90 CW/CCW
        # are Rotate OFF for a physically rotated docked
        # screen, flip picks the direction (CW = old TATE,
        # image top right; CCW = old TATE flipped, top
        # left); 180 is old Upright flipped.
        {"name": "Orientation", "id": 0, "type": "list",
         "enabled": True, "persist": True,
         "address": "0xfb000000",
         "mask": hex((~((1 << 23) | 4)) & 0xFFFFFFFF),
         "defaultval": 0, "value": 4,
         "options": [{"name": "0°", "value": hex(4)},
                     {"name": "90° CW", "value": hex(0)},
                     {"name": "90° CCW",
                      "value": hex(1 << 23)},
                     {"name": "180°",
                      "value": hex((1 << 23) | 4)}]},
        # Service Mode (DSWA bit 2, "NORMAL GAME" on the game's own
        # DIP screen) and DIP Display (DSWB bit 6, overall bit 14)
        # are two different switches, not the same thing: Service
        # Mode is the game's test/service switch, DIP Display only
        # forces the frozen DIP-switch settings screen at boot
        # (in-game pause). Both stay, default off, and DIP Display
        # must be covered by a real variable or PocketOS
        # composition from all ones leaks it ON (hardware,
        # 2026-12-24). They share one list entry since Invincibility
        # took the menu to the APF maximum of 16 settings
        # (2026-12-25): the two switches stay separate choices,
        # including both at once. The MRA keeps them as separate
        # DIP entries.
        # Mask also covers Cabinet bit 0 (forced Upright,
        # value 1 in every option) and Flip bit 1 (forced
        # 0), transferred from the removed Cabinet entry.
        dip("Service / DIP Display", 10, 0x4007,
            [("Off", 1), ("Service Mode", 4 | 1),
             ("DIP Display", (1 << 14) | 1),
             ("Both", 4 | (1 << 14) | 1)], 0),
        # No grey "Default" seed entry (Syl's standing rule): every
        # used DIP bit is covered above, proven by
        # validate_interact_preset() on every package build.
    ]
    # Hitbox order (Syl, 2026-12-29): Hitbox sits in the
    # comfort block, Weapon Assist / Weapon Select / Hitbox / Lives,
    # as in Gradius/Salamander. Order only, ids unchanged.
    _order = ["Coinage", "Difficulty", "Start Stage",
              "Start Loop", "Weapon Assist", "Weapon Select", "Hitbox",
              "Lives", "Bonus Life", "Allow Continue",
              "Demo Sounds", "Region", "Orientation",
              "Service / DIP Display"]
    variables.sort(key=lambda v: _order.index(v["name"]))
    preset = {"interact": {"magic": "APF_VER_1", "variables": variables,
                           "messages": None}}
    validate_interact_preset(
        preset, _order,
        0x000001,  # DSWA=01 DSWB=00 TJUMP=00 (Japan)
        merged_orientation=True)
    return preset


def outzone_preset():
    # DIP layout same bytes as Truxton (DSWA/DSWB/TJUMP), values
    # and defaults from MAME's outzone definitions and the upstream
    # MRA (defaults 00,00,00 = Japan). Differences: no Cabinet
    # (DSWA bit 0 unused), no Allow Continue / DIP Display (DSWB
    # bit 14 is Invincibility, bit 15 unused), Region is a 4-bit
    # jumper with nine distinct regions (Japan repeats at 9-15,
    # offered once). The unused bits 0 and 15 are covered by the
    # Service Mode variable's mask so they cannot leak 1 from
    # PocketOS all-ones composition; no grey Default entry.
    # Menu order mirrors Truxton's approved order.
    variables = [
        coinage([("1 Coin/1 Credit", 0x00), ("1 Coin/2 Credits", 0x10), ("2 Coins/1 Credit", 0x20), ("2 Coins/3 Credits", 0x30)],
                [("1 Coin/1 Credit", 0x00), ("1 Coin/2 Credits", 0x40), ("2 Coins/1 Credit", 0x80), ("2 Coins/3 Credits", 0xC0)]),
        dip("Difficulty", 3, 0x300, [("Easy", 0x100), ("Normal (default)", 0x000), ("Hard", 0x200), ("Very Hard", 0x300)], 1),
        weapons(),
        # Start Stage / Start Loop (Syl, 2026-12-26): free
        # status bits 16:14 / 18:17, non-persistent like
        # Truxton's, right after Difficulty. Seven stages
        # with a separate loop word in the program; rank
        # derives from the seeded checkpoint/stage/loop, so
        # Loop 2/3 start at the played-through difficulty.
        # Changing Stage/Loop reboots to the original title;
        # the player coins and starts by hand and the chosen
        # stage applies at game start; attract,
        # continue and join are untouched (outzone_stage).
        # No established stage names exist (Shmups Wiki
        # lists Stage 1-7 only), so plain numbers.
        status_list("Start Stage", 14, 14,
                    ["1", "2", "3", "4", "5", "6", "7"]),
        status_list("Start Loop", 15, 17, ["1", "2", "3"]),
        dip("Lives", 5, 0x3000, [("5", 0x1000), ("3 (default)", 0x0000),
                                 ("2", 0x2000), ("1", 0x3000)], 1),
        # Bonus Life strict numeric order (Syl, 2026-12-28):
        # first threshold ascending (200k, then the two 300k
        # choices), finite 300k Only before repeating Every
        # 300k at the equal threshold, None last; default
        # choice unchanged (Every 300k, default index 2).
        dip("Bonus Life", 4, 0xC00,
            [("200k and 500k", 0x400), ("300k Only", 0x800),
             ("Every 300k", 0x000), ("None", 0xC00)], 2),
        check("Invincibility", 6, 14, 1 << 14, False),
        check("Demo Sounds", 7, 3, 0, True),
        # Region mask covers the whole TJUMP byte (unused jumper
        # bits forced 0); nine distinct regions, Japan once.
        dip("Region", 11, 0xFF0000,
            [("Japan", 0x00000), ("USA", 0x10000),
             ("Europe", 0x20000), ("Hong Kong", 0x30000),
             ("Korea", 0x40000), ("Taiwan", 0x50000),
             ("Taiwan (Spacy)", 0x60000), ("USA (Romstar)", 0x70000),
             ("Hong Kong & China", 0x80000)], 0),
        orientation(),
        # Service Mode (DSWA bit 2); mask also covers the unused
        # DSWA bit 0 and DSWB bit 15, forced 0 in both states.
        {"name": "Service Mode", "id": 10, "type": "check",
         "enabled": True, "persist": True, "address": "0xfa000000",
         "mask": hex((~(0x8007)) & 0xFFFFFFFF), "defaultval": 0,
         "value": 4, "value_off": 0},
    ]
    # Menu order (Syl, 2026-12-30): Coinage, Difficulty,
    # Start Stage, Start Loop, comfort block, Lives.
    # Order only, ids unchanged, no Settings migration.
    _order = ['Coinage', 'Difficulty', 'Start Stage', 'Start Loop', 'Weapon Assist', 'Invincibility', 'Lives', 'Bonus Life', 'Demo Sounds', 'Region', 'Orientation', 'Service Mode']
    variables.sort(key=lambda v: _order.index(v["name"]))
    preset = {"interact": {"magic": "APF_VER_1", "variables": variables,
                           "messages": None}}
    validate_interact_preset(
        preset,
        ["Coinage", "Difficulty", "Start Stage", "Start Loop",
         "Weapon Assist", "Invincibility", "Lives", "Bonus Life",
         "Demo Sounds", "Region", "Orientation", "Service Mode"],
        0x000000, merged_orientation=True)  # DSWA=00 DSWB=00 TJUMP=00 (Japan)
    return preset


def hellfire_preset(variant="main"):
    # Hellfire (2P set, pcb 3) is horizontal: MOD carries no
    # vertical bit and no dipflip xor (0x8030), and there is no
    # Rotate screen entry -- the status bit only gates the
    # scaler rotation for vertical games, so it would be a dead
    # toggle here. Flip Screen (DSWA bit 1, cocktail flip) was
    # removed 2026-12-28, normal forced by the Service Mode
    # mask below. DIP values follow the upstream MRA and
    # the Hellfire DIP sheet, cross-checked against MAME; defaults
    # are the MRA's (00,00,00 = Japan). Menu order mirrors the
    # other games: Difficulty, Start Stage, Start Loop, then
    # the comfort block (Turbo Shot, Hitbox), Region right
    # after Demo Sounds, service entry last (Syl, 2026-12-30). The
    # unused DSWA bit 0 and DSWB bit 15 are covered by the Service
    # Mode variable's mask so they cannot leak 1; no grey Default.
    # Alternative (Syl, 2026-12-26): the 1P set (hellfire1),
    # alternating players. Same board/layout; DSWA bit 0 is
    # Cabinet (forced Upright, no setting since 2026-12-27)
    # and DSWB bit 15 Allow Continue
    # (Yes default), mirroring Zero Wing (1P, Checkpoints); Region keeps the
    # fixed TJUMP bits 16,17 wiring with Japan default. Start
    # Stage/Loop ride the same status bits, substituted at the
    # 1P set's own RAM addresses (hellfire_stage, MOD 0x8038).
    variables = [
        # No Coinage setting (Syl, 2026-12-28): Hellfire's
        # coin DIPs are the explicit A/B table (Coin A coins
        # per credit, Coin B credits per coin, region-
        # conditional in MAME on top), operator pricing for
        # two denominations; the factory A 1 coin / B 2
        # credits is forced by the Service Mode mask below.
        # Uniform difficulty labels (Syl, 2026-12-25): plain
        # words only, no DIP-sheet rank letters.
        dip("Difficulty", 3, 0x300, [("Easy", 0x100), ("Normal (default)", 0x000), ("Hard", 0x200), ("Very Hard", 0x300)], 1),
        {"name": "Turbo Shot", "id": 13, "type": "check",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~(1 << 13)) & 0xFFFFFFFF), "defaultval": 0,
         "value": 1 << 13, "value_off": 0},
        # Start Stage / Start Loop (Syl, 2026-12-26): free
        # status bits 16:14 / 18:17, non-persistent like
        # Truxton's, right after Difficulty. Six stages with
        # a separate loop word in the program; rank and music
        # derive from the substituted words, so Loop 2/3 start
        # at the played-through difficulty. Changing
        # Stage/Loop reboots to the original title; the
        # player coins and starts by hand and the chosen
        # stage applies at game start; attract, continue and
        # join are untouched (hellfire_stage). Stage names
        # are the six planets' established names (Toaplan
        # Wiki stage list; the arcade program shows only the
        # stage number), numbered like Truxton's.
        status_list("Start Stage", 14, 14,
                    ["1 Hoggr", "2 Qat", "3 Syrinx", "4 Lodur",
                     "5 Urd", "6 Pholus"]),
        status_list("Start Loop", 15, 17, ["1", "2", "3"]),
        # Lives follow the upstream MRA / DIP sheet ("Player"
        # 3,1,2,5); MAME lists 3,5,4,2 for the same bits. The
        # default is 3 under both, so only the non-default labels
        # are in question -- flagged for Syl's hardware check.
        # Displayed descending (Syl, 2026-12-27), values kept:
        # 5=0x3000, 3=0, 2=0x2000, 1=0x1000.
        # Hitbox (Syl, 2026-12-29): Normal / Small /
        # Invincible in the old Invincibility slot, id 6
        # kept so a saved Invincibility migrates to
        # Invincible at install. Small is status bit 26 and
        # halves the ship window (24x12 -> 12x6) from the
        # next life, capsule pickup compensated; Invincible
        # is status bit 20 and rewrites bit 6 of the
        # boot-cached DSWB word in a real game only, since
        # Hellfire never re-reads the DIP port
        # (hellfire_hitbox). The DIP bit itself is covered
        # by the Service Mode mask below, forced 0.
        {"name": "Hitbox", "id": 6, "type": "list",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~((1 << 20) | (1 << 26))) & 0xFFFFFFFF),
         "defaultval": 0, "value": 0,
         "options": [{"name": "Normal", "value": hex(0)},
                     {"name": "Small", "value": hex(1 << 26)},
                     {"name": "Invincible",
                      "value": hex(1 << 20)}]},
        dip("Lives", 5, 0x3000, [("5", 0x3000), ("3 (default)", 0x0000),
                                 ("2", 0x2000), ("1", 0x1000)], 1),
        # "Extend" in the upstream MRA; Bonus Life for menu
        # consistency with the other games. The second schedule
        # is 100k, then 350k, then every 250k (MRA: 100k/250k).
        dip("Bonus Life", 4, 0xC00,
            [("70k 270k 200k+", 0x000), ("100k 350k 250k+", 0x400),
             ("100k Only", 0x800), ("200k Only", 0xC00)], 0),
        # 1P set only: Allow Continue (DSWB bit 15, Yes default).
        *([check("Allow Continue", 12, 15, 0, True)]
          if variant == "1p" else []),
        check("Demo Sounds", 7, 3, 0, True),
        # Region is TJUMP jumper bits 16 and 17 (values 0 Japan,
        # 1 USA, 2/3 Europe, per MAME); the mask covers the
        # whole TJUMP byte so the unused jumper bits are forced
        # to 0, and Europe is offered once, at value 2, instead
        # of twice. The MRA below keeps both Europe combinations.
        dip("Region", 11, 0xFF0000,
            [("Japan", 0x00000), ("USA", 0x10000),
             ("Europe", 0x20000)], 0),
        # Service Mode (DSWA bit 2, "Test Mode" in the upstream
        # MRA); the mask also covers Flip bit 1 (forced normal,
        # 0 in both states; Flip Screen removed 2026-12-28,
        # coverage transferred here) and the coin bits 7:4
        # (forced factory A 1/B 2, 0 in both states; Coinage
        # A/B removed 2026-12-28) and DSWB bit 14 (the
        # Invincibility DIP, folded into Hitbox 2026-12-29,
        # forced 0 in both states). On the main set it also
        # covers the unused DSWA bit 0 and DSWB bit 15, forced
        # 0 in both states. On the 1P set bit 15 is Allow
        # Continue and bit 0 is Cabinet, forced Upright (1 in
        # both states; Cabinet removed 2026-12-27).
        {"name": "Service Mode", "id": 10, "type": "check",
         "enabled": True, "persist": True, "address": "0xfa000000",
         "mask": hex((~(0x40F7 if variant == "1p"
                        else 0xC0F7)) & 0xFFFFFFFF),
         "defaultval": 0,
         "value": 5 if variant == "1p" else 4,
         "value_off": 1 if variant == "1p" else 0},
    ]
    # Menu order (Syl, 2026-12-30): Coinage, Difficulty,
    # Start Stage, Start Loop, comfort block, Lives.
    # Order only, ids unchanged, no Settings migration.
    _order = ['Difficulty', 'Start Stage', 'Start Loop', 'Turbo Shot', 'Hitbox', 'Lives', 'Bonus Life', 'Allow Continue', 'Demo Sounds', 'Region', 'Service Mode']
    variables.sort(key=lambda v: _order.index(v["name"]))
    preset = {"interact": {"magic": "APF_VER_1", "variables": variables,
                           "messages": None}}
    if variant == "1p":
        validate_interact_preset(
            preset,
            ["Difficulty", "Start Stage", "Start Loop",
             "Turbo Shot", "Hitbox", "Lives",
             "Bonus Life",
             "Allow Continue", "Demo Sounds", "Region",
             "Service Mode"],
            0x000001,  # DSWA=01 DSWB=00 TJUMP=00 (Japan, Upright)
            rotate_default=None)
    else:
        validate_interact_preset(
            preset,
            ["Difficulty", "Start Stage", "Start Loop",
             "Turbo Shot", "Hitbox", "Lives",
             "Bonus Life",
             "Demo Sounds", "Region", "Service Mode"],
            0x000000,  # DSWA=00 DSWB=00 TJUMP=00 (Japan)
            rotate_default=None)  # horizontal: no Rotate entry
    region = next(v for v in variables if v["name"] == "Region")
    region_options = [(o["name"], int(o["value"], 16))
                      for o in region["options"]]
    if region_options != [("Japan", 0x00000), ("USA", 0x10000),
                          ("Europe", 0x20000)]:
        sys.exit(f"Hellfire Region must use TJUMP bits 16,17: "
                 f"{region_options}")
    return preset


def zerowing_preset(variant="main"):
    # Zero Wing (2P set, pcb 0) is horizontal like Hellfire: MOD
    # carries neither the vertical bit nor the dipflip xor
    # (0x8000), and there is no Rotate screen entry -- the
    # status bit only gates the scaler rotation for vertical
    # games, so it would be a dead toggle here. Flip Screen
    # (DSWA bit 1) was removed 2026-12-28, normal forced by
    # the Service Mode mask below. DIP values follow
    # MAME's zerowing definitions, cross-checked against the
    # upstream MRA; defaults are the MRA's (00,00,00 = USA).
    # Menu order mirrors Hellfire: Difficulty, Start Stage,
    # Start Loop, comfort block, Region right after Demo
    # Sounds, service entry last (Syl, 2026-12-30). The unused DSWA bit 0 and DSWB bit 15 are
    # covered by the Service Mode variable's mask so they cannot
    # leak 1; no grey Default entry.
    # Alternative (Syl, 2026-12-25): the 1P set (zerowing1),
    # alternating players with checkpoints and full power-down.
    # Same board/layout/MOD; DSWA bit 0 is Cabinet (forced
    # Upright, no setting since 2026-12-27), DSWB
    # bit 15 Allow Continue, and Region widens to TJUMP bits
    # 16,17 (Japan 0, USA 1, Europe 2/3). Presented as the
    # Japan set, so Region defaults to Japan and the coin labels
    # below are the non-Europe table, as on the main entry.
    variables = [
        # Coinage is region-conditional in MAME (the upstream MRA
        # ids flatten both tables: 7 ids for Coin A, 8 for Coin
        # B). The labels below are the USA table, matching the
        # default Region; Europe swaps in the other table (Coin A
        # 1/1, 2/1, 3/1, 4/1; Coin B 1/2, 1/3, 1/4, 1/6), which
        # the Pocket list cannot express per region.
        coinage([("1 Coin/1 Credit", 0x00), ("1 Coin/2 Credits", 0x10), ("2 Coins/1 Credit", 0x20), ("2 Coins/3 Credits", 0x30)],
                [("1 Coin/1 Credit", 0x00), ("1 Coin/2 Credits", 0x40), ("2 Coins/1 Credit", 0x80), ("2 Coins/3 Credits", 0xC0)]),
        # Uniform difficulty labels (Syl, 2026-12-25).
        dip("Difficulty", 3, 0x300, [("Easy", 0x100), ("Normal (default)", 0x000), ("Hard", 0x200), ("Very Hard", 0x300)], 1),
        {"name": "Turbo Shot", "id": 13, "type": "check",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~(1 << 13)) & 0xFFFFFFFF), "defaultval": 0,
         "value": 1 << 13, "value_off": 0},
        # Disable Red Flash (Syl, 2026-12-25): both arcade sets
        # flash the screen solid red for one frame on every
        # kill (standalone layer 1 Y scroll write 0x8000, or
        # 0x0680 flipped; ROM 0x188/0x192). Persistent status
        # bit 19, Off by default so the original effect stays;
        # On replaces that write with the remembered scroll
        # shadow in the HDL (zerowing_flash) without rebooting.
        # Right after Turbo Shot, like Truxton's Start
        # Stage/Loop.
        {"name": "Disable Red Flash", "id": 19, "type": "check",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~(1 << 19)) & 0xFFFFFFFF), "defaultval": 0,
         "value": 1 << 19, "value_off": 0},
        # Start Stage / Start Loop (Syl, 2026-12-26): free
        # status bits 16:14 / 18:17, non-persistent like
        # Truxton's, right after Disable Red Flash. The stage
        # counter is unbounded in the program (loop is
        # counter/8, rank derives from it), so Loop 2/3 start
        # at the played-through difficulty. Changing
        # Stage/Loop reboots to the original warning and
        # title; the player coins and starts by hand and the
        # chosen stage applies at game start; attract and
        # continue are
        # untouched (zerowing_stage). Stage names are the
        # eight areas' established names (StrategyWiki /
        # Toaplan Wiki stage lists; the arcade program shows
        # only the stage number), numbered like Truxton's.
        status_list("Start Stage", 14, 14,
                    ["1 Natols", "2 Legrous", "3 Pleades",
                     "4 Aquese", "5 Submarine Tunnel",
                     "6 Barricade Zone", "7 Bellon",
                     "8 Gerbarra"]),
        status_list("Start Loop", 15, 17, ["1", "2", "3"]),
        # Hitbox (Syl, 2026-12-30): Normal / Small /
        # Invincible in the old Invincibility slot, id 6
        # kept so a saved Invincibility migrates to
        # Invincible at install. Invincible forces the
        # DSWB bit 14 no-death DIP in a real game only
        # (zerowing_hitbox); Small is status bit 26 and
        # halves the ship window 16x10 -> 8x5 px from the
        # next life, capsule pickup compensated. The DIP
        # bit itself is covered by the Service Mode mask
        # below, forced 0. Comfort block after Start
        # Stage/Loop, before Lives, as in Truxton/Fire Shark.
        {"name": "Hitbox", "id": 6, "type": "list",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~((1 << 20) | (1 << 26))) & 0xFFFFFFFF),
         "defaultval": 0, "value": 0,
         "options": [{"name": "Normal", "value": hex(0)},
                     {"name": "Small", "value": hex(1 << 26)},
                     {"name": "Invincible",
                      "value": hex(1 << 20)}]},
        dip("Lives", 5, 0x3000, [("5", 0x1000), ("4", 0x2000),
                                 ("3 (default)", 0x0000), ("2", 0x3000)], 2),
        # "Extend" in the upstream MRA; Bonus Life for menu
        # consistency, schedules from MAME.
        dip("Bonus Life", 4, 0xC00,
            [("200k 700k 500k+", 0x000),
             ("500k 1500k 1000k+", 0x400),
             ("500k Only", 0x800), ("None", 0xC00)], 0),
        # 1P set only: Allow Continue (DSWB bit 15, Yes default).
        *([check("Allow Continue", 12, 15, 0, True)]
          if variant == "1p" else []),
        check("Demo Sounds", 7, 3, 0, True),
        # Region mask covers the whole TJUMP byte so the unused
        # jumper bits are forced to 0 instead of leaking 1.
        # Main 2P set: TJUMP bit 17 (0 USA, 1 Europe). 1P set:
        # bits 16,17 (Japan 0, USA 1, Europe 2 and 3; Europe
        # offered once, at MAME's default value 3).
        dip("Region", 11, 0xFF0000,
            [("Japan", 0x00000), ("USA", 0x10000),
             ("Europe", 0x30000)]
            if variant == "1p" else
            [("USA", 0x00000), ("Europe", 0x20000)], 0),
        # Service Mode (DSWA bit 2, "Test Mode" in the upstream
        # MRA); the mask also covers Flip bit 1 (forced normal,
        # 0 in both states; Flip Screen removed 2026-12-28,
        # coverage transferred here) and the Invincibility DIP
        # bit 14, forced 0 (Hitbox Invincible forces it in a
        # real game only, 2026-12-30). On the main set it also
        # covers the unused DSWA bit 0 and DSWB bit 15, forced
        # 0 in both states. On the 1P set bit 15 is Allow
        # Continue and bit 0 is Cabinet, forced Upright (1 in
        # both states; Cabinet removed 2026-12-27).
        {"name": "Service Mode", "id": 10, "type": "check",
         "enabled": True, "persist": True, "address": "0xfa000000",
         "mask": hex((~(0x4007 if variant == "1p"
                        else 0xC007)) & 0xFFFFFFFF),
         "defaultval": 0,
         "value": 5 if variant == "1p" else 4,
         "value_off": 1 if variant == "1p" else 0},
    ]
    # Menu order (Syl, 2026-12-30): Coinage, Difficulty,
    # Start Stage, Start Loop, comfort block, Lives.
    # Order only, ids unchanged, no Settings migration.
    _order = ['Coinage', 'Difficulty', 'Start Stage', 'Start Loop', 'Turbo Shot', 'Disable Red Flash', 'Hitbox', 'Lives', 'Bonus Life', 'Allow Continue', 'Demo Sounds', 'Region', 'Service Mode']
    variables.sort(key=lambda v: _order.index(v["name"]))
    preset = {"interact": {"magic": "APF_VER_1", "variables": variables,
                           "messages": None}}
    if variant == "1p":
        validate_interact_preset(
            preset,
            ["Coinage", "Difficulty", "Start Stage", "Start Loop",
             "Turbo Shot", "Disable Red Flash", "Hitbox",
             "Lives",
             "Bonus Life", "Allow Continue", "Demo Sounds",
             "Region", "Service Mode"],
            0x000001,  # DSWA=01 DSWB=00 TJUMP=00 (Japan, Upright)
            rotate_default=None)
    else:
        validate_interact_preset(
            preset,
            ["Coinage", "Difficulty", "Start Stage", "Start Loop",
             "Turbo Shot", "Disable Red Flash", "Hitbox",
             "Lives",
             "Bonus Life", "Demo Sounds", "Region", "Service Mode"],
            0x000000,  # DSWA=00 DSWB=00 TJUMP=00 (USA)
            rotate_default=None)
    return preset


def demonsworld_preset(variant="set12"):
    # Demon's World / Horror Story (TP-016, pcb 8) is horizontal:
    # MOD 0x8080, no Rotate screen entry. Flip Screen was
    # removed 2026-12-28, normal forced: the Service Mode mask
    # already covered the Flip bit (0x8007), so only the menu
    # entry goes; its values already carried bit 1 = 0.
    # DIP values/defaults follow MAME. Coinage is conditional in
    # the program (region/jumper tables); the Pocket list cannot
    # express that, so labels follow the default region table
    # for each set group and the limitation is documented here.
    # Sets 1-2 default Region Toaplan (TJUMP=01) with the
    # Europe Coins JP2 jumper forced off by the Region mask;
    # sets 3-5 default World/Taito Japan (TJUMP=02).
    if variant == "set12":
        coin_a = [("1 Coin/1 Credit", 0x00),
                  ("1 Coin/2 Credits", 0x10),
                  ("2 Coins/1 Credit", 0x20),
                  ("2 Coins/3 Credits", 0x30)]
        coin_b = [("1 Coin/1 Credit", 0x00),
                  ("1 Coin/2 Credits", 0x40),
                  ("2 Coins/1 Credit", 0x80),
                  ("2 Coins/3 Credits", 0xC0)]
        # Japan first (Syl, 2026-12-27); default stays
        # Toaplan, now index 1.
        territory = dip("Region", 11, 0xFF0000,
                        [("Japan/Taito Corp", 0x000000),
                         ("Toaplan", 0x010000)], 1)
        composed = 0x010000
    else:
        coin_a = [("1 Coin/1 Credit", 0x00),
                  ("2 Coins/1 Credit", 0x10),
                  ("3 Coins/1 Credit", 0x20),
                  ("4 Coins/1 Credit", 0x30)]
        coin_b = [("1 Coin/2 Credits", 0x00),
                  ("1 Coin/3 Credits", 0x40),
                  ("1 Coin/4 Credits", 0x80),
                  ("1 Coin/6 Credits", 0xC0)]
        # Japan, then US variants, then World (Syl,
        # 2026-12-27); default stays World, now index 3.
        territory = dip("Region", 11, 0xFF0000,
                        [("Japan/Taito Corp", 0x000000),
                         ("US/Toaplan", 0x030000),
                         ("US/Taito America", 0x010000),
                         ("World/Taito Japan", 0x020000)], 3)
        composed = 0x020000
    variables = [
        # Coinage only on Sets 1-2 (simple table); Sets 3-5
        # carry the explicit A/B table, removed 2026-12-28
        # with the factory A 1/B 2 forced by the Service
        # Mode mask below.
        *([coinage(coin_a, coin_b)]
          if variant == "set12" else []),
        dip("Difficulty", 3, 0x300, [("Easy", 0x100), ("Normal (default)", 0x000), ("Hard", 0x200), ("Very Hard", 0x300)], 1),
        # No Turbo Shot here (Syl, 2026-12-25): the PCB's
        # native Rapid Shot button already covers it.
        # Start Stage (Syl, 2026-12-26): ten stages, plain
        # numbers (no established names), non-persistent;
        # no Start Loop (no loop word/rank progression).
        status_list("Start Stage", 14, 14,
                    [str(i) for i in range(1, 11)], hi_bit=24),
        dip("Lives", 5, 0x3000, [("5", 0x1000), ("3 (default)", 0x0000),
                                 ("2", 0x2000), ("1", 0x3000)], 1),
        dip("Bonus Life", 4, 0xC00,
            [("30K, every 100K", 0x000), ("50K and 100K", 0x400),
             ("100K Only", 0x800), ("None", 0xC00)], 0),
        check("Invincibility", 6, 14, 1 << 14, False),
        check("Demo Sounds", 7, 3, 0, True),
        territory,
        # Service Mode mask also covers Flip bit 1 (forced
        # normal, 0 in both states), unused DSWA bit 0 and
        # DSWB bit 15, forced 0; on Sets 3-5 it also covers
        # the coin bits 7:4 (forced factory A 1/B 2); no
        # grey Default.
        {"name": "Service Mode", "id": 10, "type": "check",
         "enabled": True, "persist": True, "address": "0xfa000000",
         "mask": hex((~(0x8007 if variant == "set12"
                        else 0x80F7)) & 0xFFFFFFFF),
         "defaultval": 0, "value": 4, "value_off": 0},
    ]
    # Menu order (Syl, 2026-12-30): Coinage, Difficulty,
    # Start Stage, Start Loop, comfort block, Lives.
    # Order only, ids unchanged, no Settings migration.
    _order = ['Coinage', 'Difficulty', 'Start Stage', 'Invincibility', 'Lives', 'Bonus Life', 'Demo Sounds', 'Region', 'Service Mode']
    variables.sort(key=lambda v: _order.index(v["name"]))
    preset = {"interact": {"magic": "APF_VER_1", "variables": variables,
                           "messages": None}}
    validate_interact_preset(
        preset,
        (["Coinage"] if variant == "set12" else []) +
        ["Difficulty", "Start Stage", "Invincibility",
         "Lives", "Bonus Life", "Demo Sounds", "Region",
         "Service Mode"],
        composed,
        rotate_default=None)
    return preset


def fireshark_preset(variant="main"):
    # Fire Shark (TP-017, pcb 5) is vertical like Truxton/Out
    # Zone: MOD 0x8055 (vertical + dipflip xor + pcb 5);
    # Orientation is the merged status-word list, DIP Flip
    # bit 1 ("Screen Rotation" in the upstream MRA) covered
    # by the Service Mode mask, forced 0. DIP values follow the
    # upstream MRA, except Region defaults to Europe as in
    # MAME (DSWA=00, DSWB=00, TJUMP=02). Menu order mirrors the other games: gameplay first,
    # Turbo Shot (smart) after Difficulty, Region right after Demo
    # Sounds, display group lower, service entry last. The
    # unused DSWA bit 0 is covered by the Service Mode variable's
    # mask so it cannot leak 1; no grey Default entry.
    # Alternatives (Syl, 2026-12-24, curated four since the
    # Jiao! Jiao! Jiao! China set was dropped 2026-12-25 as a
    # coinage-only duplicate of Same! 2P): Same! Same! Same!
    # 2P/1P, Fire Shark Korea easier/harder. Same
    # board/layout/MOD; only the TJUMP byte
    # (and, on the 1P set, the forced-Upright Cabinet bit,
    # the absent coin DIPs and
    # MOD bit 3 flagging its shifted player struct for the
    # smart-Turbo snoop) differs, per MAME's toaplan1
    # definitions.
    # No Coinage setting (Syl, 2026-12-28): the Fire Shark
    # family coin DIPs are the explicit A/B table (Coin A
    # coins per credit, Coin B credits per coin), operator
    # pricing for two denominations; the factory A 1 coin /
    # B 2 credits is forced by the Service Mode mask below
    # (Same! 1P already had no coin DIPs).
    variables = []
    if variant == "main":
        region_vars = [
            # USA, Europe, variant after (Syl, 2026-12-27);
            # default stays Europe, now index 1.
            dip("Region", 11, 0xFE0000,
                [("USA", 0x40000), ("Europe", 0x20000),
                 ("USA (Romstar)", 0x00000)], 1),
            # Region Notice is inverted (bit 16 = 0 shows it).
            # The APF key is value_off, not valueoff: with the
            # wrong key PocketOS used 0 for both states and the
            # toggle stayed ON (Syl, 2026-12-24). Off by
            # default (Syl, 2026-12-30): no region warning
            # screen unless the player turns it back On.
            check("Region Notice", 8, 16, 0, False),
        ]
    elif variant == "territory":
        # Same 2P / Korea sets: no Region jumper; Region
        # Notice is TJUMP bits 16,17 (0 = show, 3 = hide in
        # MAME). Mask covers the whole TJUMP byte. Off by
        # default like the main set (Syl, 2026-12-30).
        region_vars = [
            {"name": "Region Notice", "id": 8, "type": "check",
             "enabled": True, "persist": True,
             "address": "0xfa000000",
             "mask": hex((~0xFF0000) & 0xFFFFFFFF),
             "defaultval": 0, "value": 0, "value_off": 0x30000},
        ]
    elif variant == "cabinet":
        # Same 1P set: Cabinet is DSWA bit 0, forced Upright
        # (no Cabinet setting since 2026-12-27), no coin DIPs
        # (DSWA bits 4-7 unknown) and no TJUMP use; the Service
        # Mode mask below covers those unused bits (forced 0)
        # plus the Cabinet bit (forced 1), transferred from
        # the removed Cabinet entry (mask was 0xFF00F1).
        region_vars = []
    else:
        raise ValueError(f"unknown fireshark variant {variant!r}")
    variables += [
        # Uniform difficulty labels (Syl, 2026-12-25): plain
        # words only, no DIP-sheet rank letters.
        dip("Difficulty", 3, 0x300, [("Easy", 0x100), ("Normal (default)", 0x000), ("Hard", 0x200), ("Very Hard", 0x300)], 1),
        # Smart turbo (Syl, 2026-12-25): the red weapon is a
        # continuous flamethrower that needs Shot held steady
        # to reach full length, so the core suspends the pulse
        # train while it is equipped (work-RAM snoop,
        # fireshark_red) and resumes it for blue/green. Same
        # status bit 13 as the other games' Turbo Shot.
        weapons(smart=True),
        # Weapon Select (Syl, 2026-12-30): same free status
        # bits 22:21 and id 21 as Truxton's, non-persistent,
        # Original by default. A colour switches both
        # players live in game exactly like a capsule pickup
        # (power level preserved) and reapplies at every
        # respawn at level 1 (fireshark_weapon). Blue is the
        # Spread Shot, green the Beam, red Fire.
        status_list("Weapon Select", 21, 21,
                    ["Original", "Blue - Spread Shot",
                     "Green - Beam", "Red - Fire"]),
        # Start Stage / Start Loop (Syl, 2026-12-26): free
        # status bits 16:14 / 18:17 like the sibling games,
        # non-persistent, displayed right after Difficulty. Ten
        # stages (Operation A-J, Toaplan Wiki) overflow the
        # 3-bit stage field, so stage bit 3 rides free status
        # bit 24 (hi_bit), gated to pcb 5 in the HDL.
        status_list("Start Stage", 14, 14,
                    ["1 Operation A", "2 Operation B",
                     "3 Operation C", "4 Operation D",
                     "5 Operation E", "6 Operation F",
                     "7 Operation G", "8 Operation H",
                     "9 Operation I", "10 Operation J"],
                    hi_bit=24),
        status_list("Start Loop", 15, 17, ["1", "2", "3"]),
        # "Hero Counts" in the upstream MRA.
        dip("Lives", 5, 0x3000, [("5", 0x1000), ("4", 0x2000),
                                 ("3 (default)", 0x0000), ("2", 0x3000)], 2),
        # "Extend" in the upstream MRA.
        # Bonus Life order (Syl, 2026-12-27): 50k/150k,
        # 70k/200k, 100k, None -- recurring thresholds
        # ascending, the single 100k after them, None
        # last; default choice unchanged (index 0 -> 1).
        dip("Bonus Life", 4, 0xC00,
            [("50k/150k", 0x400), ("70k/200k", 0x000),
             ("100k", 0x800), ("None", 0xC00)], 1),
        # "Continue Play" in the upstream MRA.
        check("Allow Continue", 6, 15, 0, True),
        # Hitbox (Syl, 2026-12-27): Normal / Small /
        # Invincible in the old Invincibility slot, id 12
        # kept so a saved Invincibility migrates to
        # Invincible at install. Invincible forces the
        # DSWB bit 14 no-death DIP in a real game only
        # (fireshark_hitbox); Small is status bit 26 and
        # halves the ship window (24x16 -> 12x8 Fire
        # Shark/Korea harder, 24x12 -> 12x6 Same!/Korea
        # easier) from the next life, capsule pickup
        # compensated. The DIP bit itself is covered by
        # the Service Mode mask below, forced 0.
        {"name": "Hitbox", "id": 12, "type": "list",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~((1 << 20) | (1 << 26))) & 0xFFFFFFFF),
         "defaultval": 0, "value": 0,
         "options": [{"name": "Normal", "value": hex(0)},
                     {"name": "Small", "value": hex(1 << 26)},
                     {"name": "Invincible",
                      "value": hex(1 << 20)}]},
        # "Advertise Sound" in the upstream MRA.
        check("Demo Sounds", 7, 3, 0, True),
        # Region is TJUMP bits 17,18; the mask also covers the
        # unused jumper bits 19-23, forced to 0. Bit 16 is the
        # separate Region Notice check below. MAME's names
        # for the three jumper values are Europe (02, default),
        # USA (04) and USA (Romstar) (00); the upstream MRA's
        # USA-0/USA-1 labels hid that the first is Romstar.
        ] + region_vars + [
        orientation(),
        # Service Mode (DSWA bit 2, "Test Mode" in the upstream
        # MRA); mask also covers the unused DSWA bit 0, forced 0
        # in both states, and the coin bits 7:4 (forced
        # factory A 1/B 2; Coinage A/B removed 2026-12-28).
        # Cabinet variant (Same! 1P): the mask additionally
        # covers the coin/TJUMP unused bits and the Cabinet
        # bit, forced Upright (1 in both states).
        {"name": "Service Mode", "id": 10, "type": "check",
         "enabled": True, "persist": True, "address": "0xfa000000",
         "mask": hex((~(0xFF40F7 if variant == "cabinet"
                        else 0x40F7)) & 0xFFFFFFFF),
         "defaultval": 0,
         "value": 5 if variant == "cabinet" else 4,
         "value_off": 1 if variant == "cabinet" else 0},
    ]
    # Hitbox order (Syl, 2026-12-29): Weapon Assist and
    # Hitbox sit in the comfort block after Start Stage /
    # Start Loop and before Lives, as in Gradius/Salamander.
    # Order only, ids unchanged.
    _order = ["Difficulty", "Start Stage", "Start Loop",
              "Weapon Assist", "Weapon Select", "Hitbox",
              "Lives", "Bonus Life",
              "Allow Continue", "Demo Sounds", "Region",
              "Region Notice", "Orientation", "Service Mode"]
    variables.sort(key=lambda v: _order.index(v["name"]))
    preset = {"interact": {"magic": "APF_VER_1", "variables": variables,
                           "messages": None}}
    base = ["Difficulty", "Start Stage", "Start Loop",
            "Weapon Assist", "Weapon Select", "Hitbox",
            "Lives",
            "Bonus Life", "Allow Continue",
            "Demo Sounds"]
    tail = ["Orientation", "Service Mode"]
    orders = {
        # Composed defaults carry Region Notice Off
        # (Syl, 2026-12-30): main TJUMP 0x03 (Europe +
        # notice hidden), territory TJUMP 0x03 (hidden).
        "main": (base + ["Region", "Region Notice"] + tail,
                 0x030000),
        "territory": (base + ["Region Notice"] + tail,
                      0x030000),
        "cabinet": (base + tail, 0x000001),
    }
    order, composed = orders[variant]
    validate_interact_preset(preset, order, composed,
                             merged_orientation=True)
    return preset


def vimana_preset(region_default=2):
    # Vimana (TP-019, pcb 6) is vertical like Fire Shark: MOD
    # 0x8065, merged Orientation list, DIP Flip bit 1 covered
    # by the Service Mode mask, forced 0. DSWB and
    # TJUMP are wired inverted on the board; the preset values
    # are the pre-inversion switch bytes, exactly as MAME's DIP
    # definitions and the upstream MRA list them (the core
    # inverts on Z80 read). Coinage is region-conditional like
    # Hellfire (upstream MRA ids flatten both tables); labels are
    # the Japan table. Region is the 4-bit TJUMP jumper (MAME
    # mask 0x0f; the upstream MRA's bits="16,19" with 16 ids is
    # shorthand) -- distinct regions offered once. Default
    # Europe (TJUMP 02) for the World set per MAME, Japan (00)
    # for the Japan alternative. Unused DSWA bit 0 covered by
    # the Service Mode mask. No Turbo Shot setting (Syl,
    # 2026-12-25): Shot B must stay free to tap for the twin
    # shot or hold to charge; Rapid Shot is a separate button
    # on X instead (INPUT_VIMANA, pulsed in truxton_top).
    regions = [("Japan", 0x00000), ("USA", 0x10000),
               ("Europe", 0x20000), ("Hong Kong", 0x30000),
               ("Korea", 0x40000), ("Taiwan", 0x50000)]
    variables = [
        # No Coinage setting (Syl, 2026-12-28): explicit A/B
        # coin table, factory A 1/B 2 forced by the Service
        # Mode mask below.
        dip("Difficulty", 3, 0x300, [("Easy", 0x100), ("Normal (default)", 0x000), ("Hard", 0x200), ("Very Hard", 0x300)], 1),
        # Start Stage / Start Loop (Syl, 2026-12-26): six
        # stages, plain numbers (no established names),
        # non-persistent, right after Difficulty where the
        # siblings put Turbo Shot (Vimana has none).
        status_list("Start Stage", 14, 14,
                    [str(i) for i in range(1, 7)]),
        status_list("Start Loop", 15, 17, ["1", "2", "3"]),
        dip("Lives", 5, 0x3000, [("5", 0x1000), ("4", 0x2000),
                                 ("3 (default)", 0x0000), ("2", 0x3000)], 2),
        dip("Bonus Life", 4, 0xC00,
            [("70k/200k", 0x000), ("100k/250k", 0x400),
             ("100k Only", 0x800), ("200k Only", 0xC00)], 0),
        check("Allow Continue", 6, 15, 0, True),
        check("Invincibility", 12, 14, 1 << 14, False),
        auto_bomb(),
        check("Demo Sounds", 7, 3, 0, True),
        dip("Region", 11, 0xFF0000, regions, region_default),
        orientation(),
        # Mask also covers the coin bits 7:4 (forced factory
        # A 1/B 2; Coinage A/B removed 2026-12-28).
        {"name": "Service Mode", "id": 10, "type": "check",
         "enabled": True, "persist": True, "address": "0xfa000000",
         "mask": hex((~0x00F7) & 0xFFFFFFFF),
         "defaultval": 0, "value": 4, "value_off": 0},
    ]
    # Menu order (Syl, 2026-12-30): Coinage, Difficulty,
    # Start Stage, Start Loop, comfort block, Lives.
    # Order only, ids unchanged, no Settings migration.
    _order = ['Difficulty', 'Start Stage', 'Start Loop', 'Auto Bomb', 'Invincibility', 'Lives', 'Bonus Life', 'Allow Continue', 'Demo Sounds', 'Region', 'Orientation', 'Service Mode']
    variables.sort(key=lambda v: _order.index(v["name"]))
    preset = {"interact": {"magic": "APF_VER_1", "variables": variables,
                           "messages": None}}
    validate_interact_preset(
        preset,
        ["Difficulty", "Start Stage", "Start Loop", "Auto Bomb",
         "Invincibility", "Lives", "Bonus Life", "Allow Continue",
         "Demo Sounds", "Region", "Orientation", "Service Mode"],
        regions[region_default][1], turbo=False,
        merged_orientation=True)
    return preset


def rallybike_preset():
    # Rally Bike / Dash Yarou (TP-012, pcb 7) is vertical
    # (Syl hardware 2026-12-25: declared horizontal it launched
    # rotated 90 degrees CW with no setting to fix it):
    # MOD 0x8075, Rotate screen ON, and no Turbo Shot
    # (button 0 is Accelerator; the top also gates turbo off
    # for pcb 7). Table Type DSWA bit 0 is forced Upright
    # (no Cabinet setting since 2026-12-27). Alternating
    # two-player: the program ORs both ports in Upright,
    # so 2P Controls Shared/Dual (status bit 27, Syl
    # hardware 2026-12-29) gates the inactive pad in the
    # core instead of Cocktail flip. Region is
    # DSWB bits 12,13; DSWB bits 10,11 and the whole TJUMP byte
    # are unused and covered by the Region mask. Defaults
    # follow the upstream MRA (DSWA=01, DSWB=00). The two USA
    # regions are Taito America (01) and Romstar (11) per MAME;
    # the upstream USA/USA-1 labels said nothing (Syl,
    # 2026-12-25).
    variables = [
        # No Coinage setting (Syl, 2026-12-28): explicit A/B
        # coin table, factory A 1/B 2 forced by the Service
        # Mode mask below.
        dip("Difficulty", 3, 0x300, [("Easy", 0x100), ("Normal (default)", 0x000), ("Hard", 0x200), ("Very Hard", 0x300)], 1),
        check("Allow Continue", 6, 15, 0, True),
        check("DIP Display", 12, 14, 1 << 14, False),
        check("Demo Sounds", 7, 3, 0, True),
        dip("Region", 11, 0xFF3C00,
            [("Japan", 0x0000), ("USA (Taito America)", 0x1000),
             ("Europe", 0x2000), ("USA (Romstar)", 0x3000)], 0),
        orientation(),
        two_p_controls(),
        # Service Mode mask also covers Flip bit 1 (forced 0),
        # Cabinet bit 0 (forced Upright, 1 in both states,
        # transferred from the removed Cabinet entry) and the
        # coin bits 7:4 (forced factory A 1/B 2; Coinage A/B
        # removed 2026-12-28).
        {"name": "Service Mode", "id": 10, "type": "check",
         "enabled": True, "persist": True, "address": "0xfa000000",
         "mask": hex((~0x00F7) & 0xFFFFFFFF),
         "defaultval": 0, "value": 5, "value_off": 1},
    ]
    preset = {"interact": {"magic": "APF_VER_1", "variables": variables,
                           "messages": None}}
    validate_interact_preset(
        preset,
        ["Difficulty", "Allow Continue",
         "DIP Display", "Demo Sounds", "Region",
         "Orientation", "2P Controls", "Service Mode"],
        0x000001,  # DSWA=01 (Upright) DSWB=00 TJUMP=00
        turbo=False, merged_orientation=True)
    return preset


MRA = """<misterromdescription>
    <name>Truxton / Tatsujin</name>
    <setname>truxton</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>1988</year>
    <manufacturer>Toaplan / Taito Corporation</manufacturer>
    <players>2</players>
    <joystick>8-way</joystick>
    <rotation>Vertical (CCW)</rotation>
    <region>Japan</region>

    <switches default="01,00,00,00,00,00,00,00">
        <dip name="Cabinet" bits="0" ids="Cocktail,Upright"/>
        <dip name="Flip Screen" bits="1" ids="Off,On"/>
        <dip name="Service Mode" bits="2" ids="Off,On"/>
        <dip name="Demo Sounds" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,1/2,2/1,2/3"/>
        <dip name="Coin B" bits="6,7" ids="1/1,1/2,2/1,2/3"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Bonus Life" bits="10,11" ids="70k 270k 200k+,50k 200k 150k+,100k Only,None"/>
        <dip name="Lives" bits="12,13" ids="3,5,4,2"/>
        <dip name="DIP Display" bits="14" ids="Off,On"/>
        <dip name="Allow Continue" bits="15" ids="Yes,No"/>
        <dip name="Region" bits="16,17,18" ids="Japan,USA (Romstar),Europe,Europe,USA,USA,Europe,Europe"/>
    </switches>

    <buttons names="Shot,Bomb,Speed Down,Speed Up,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,L,R,X,Start"/>

    <rom index="1">
        <part>04</part>
    </rom>

    <rom index="0" zip="truxton.zip" md5="None">
        <!-- maincpu - starts at 0x0 -->
        <interleave output="16">
            <part name="b65_11.7k" crc="1a62379a" map="01"/>
            <part name="b65_10.7l" crc="aff5195d" map="10"/>
        </interleave>
        <part repeat="0x40000"> FF</part>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="b65_08.13e" crc="d2315b37" map="0001"/>
            <part name="b65_07.11e" crc="fb83252a" map="0010"/>
            <part name="b65_06.10e" crc="36cedcbe" map="0100"/>
            <part name="b65_05.8e" crc="81cd95f1" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- gfx2 - starts at 0x180000 -->
        <interleave output="32">
            <part name="b65_04.20c" crc="8c6ff461" map="0001"/>
            <part name="b65_03.20b" crc="58b1350b" map="0010"/>
            <part name="b65_02.20ab" crc="1dd55161" map="0100"/>
            <part name="b65_01.20a" crc="e974937f" map="1000"/>
        </interleave>

        <!-- audiocpu - starts at 0x200000 -->
        <part name="b65_09.2f" crc="1bdd4ddc"/>

        <!-- Total 0x204000 bytes -->
    </rom>
</misterromdescription>
"""

MRA_OUTZONE = """<misterromdescription>
    <name>Out Zone</name>
    <setname>outzone</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>1990</year>
    <manufacturer>Toaplan</manufacturer>
    <players>2</players>
    <joystick>8-way</joystick>
    <rotation>Vertical (CCW)</rotation>
    <region>Japan</region>

    <switches default="00,00,00,00,00,00,00,00">
        <dip name="Flip Screen" bits="1" ids="Off,On"/>
        <dip name="Service Mode" bits="2" ids="Off,On"/>
        <dip name="Demo Sounds" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,1/2,2/1,2/3"/>
        <dip name="Coin B" bits="6,7" ids="1/1,1/2,2/1,2/3"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Bonus Life" bits="10,11" ids="Every 300k,200k and 500k,300k Only,None"/>
        <dip name="Lives" bits="12,13" ids="3,5,2,1"/>
        <dip name="Invincibility" bits="14" ids="Off,On"/>
        <dip name="Region" bits="16,17,18,19" ids="Japan,USA,Europe,Hong Kong,Korea,Taiwan,Taiwan (Spacy),USA (Romstar),Hong Kong and China,Japan,Japan,Japan,Japan,Japan,Japan,Japan"/>
    </switches>

    <buttons names="Shot,Bomb,Rapid Shot,-,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,X,Y,R,Start"/>

    <rom index="1">
        <part>02</part>
    </rom>

    <rom index="0" zip="outzone.zip" md5="None">
        <!-- maincpu - starts at 0x0 -->
        <interleave output="16">
            <part name="tp_018_08.bin" crc="127a38d7" map="01"/>
            <part name="tp_018_07.bin" crc="9704db16" map="10"/>
        </interleave>
        <part repeat="0x40000"> FF</part>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="tp-018_rom5.bin" crc="c64ec7b6" map="0021"/>
            <part name="tp-018_rom6.bin" crc="64b6c5ac" map="2100"/>
        </interleave>

        <!-- gfx2 - starts at 0x180000 -->
        <interleave output="32">
            <part name="tp-018_rom2.bin" crc="6bb72d16" map="0001"/>
            <part name="tp-018_rom1.bin" crc="0934782d" map="0010"/>
            <part name="tp-018_rom3.bin" crc="ec903c07" map="0100"/>
            <part name="tp-018_rom4.bin" crc="50cbf1a8" map="1000"/>
        </interleave>

        <!-- audiocpu - starts at 0x200000 -->
        <part name="tp_018_09.bin" crc="73d8e235"/>

        <!-- Total 0x208000 bytes -->
    </rom>
</misterromdescription>
"""

# Out Zone (Harder) alternative MRA (Syl, 2026-12-26): same
# board/layout/MOD and switches as the main set; only the
# program pair differs. Mind the map order: in MAME the
# harder parts sit at the opposite offsets from the main
# set's (tp_018_07h at maincpu offset 0, tp_018_08h at
# offset 1), so 07h takes map 01 and 08h map 10 -- the
# reverse of the main set's 08/07 naming. The RAM layout
# and start handler are byte-identical to the main set's,
# so Start Stage/Loop substitution works unchanged.
MRA_OUTZONEH = (MRA_OUTZONE
    .replace("<name>Out Zone</name>",
             "<name>Out Zone (Harder)</name>")
    .replace("<setname>outzone</setname>",
             "<setname>outzoneh</setname>")
    .replace('zip="outzone.zip"', 'zip="outzoneh.zip"')
    .replace('<part name="tp_018_08.bin" crc="127a38d7" map="01"/>',
             '<part name="tp_018_07h.6h" crc="0c2ac02d" map="01"/>')
    .replace('<part name="tp_018_07.bin" crc="9704db16" map="10"/>',
             '<part name="tp_018_08h.6f" crc="ca7e48aa" map="10"/>'))

# Hellfire part names below are the merged hellfire.zip names
# (b90_14.10m etc); the upstream MRA names the same CRCs
# b90_14.0, b90_15.1, ... Coin ids are the Japan table only: the
# upstream ids flatten MAME's region-conditional coinage into
# 7/8 entries for a 2-bit switch, which no MRA reader can show.
MRA_HELLFIRE = """<misterromdescription>
    <name>Hellfire (2P)</name>
    <setname>hellfire</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>1989</year>
    <manufacturer>Toaplan (Taito License)</manufacturer>
    <players>2</players>
    <joystick>8-way</joystick>
    <rotation>Vertical (CCW)</rotation>
    <region>Japan</region>

    <switches default="00,00,00,00,00,00,00,00">
        <dip name="Flip Screen" bits="1" ids="Off,On"/>
        <dip name="Service Mode" bits="2" ids="Off,On"/>
        <dip name="Demo Sounds" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,2/1,3/1,4/1"/>
        <dip name="Coin B" bits="6,7" ids="1/2,1/3,1/4,1/6"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Bonus Life" bits="10,11" ids="70k 270k 200k+,100k 350k 250k+,100k Only,200k Only"/>
        <dip name="Lives" bits="12,13" ids="3,1,2,5"/>
        <dip name="Invincibility" bits="14" ids="Off,On"/>
        <dip name="Region" bits="16,17" ids="Japan,USA,Europe,Europe"/>
    </switches>

    <buttons names="Shot,Shot Direction,Speed Down,Speed Up,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,L,R,X,Start"/>

    <rom index="1">
        <part>03</part>
    </rom>

    <rom index="0" zip="hellfire.zip" md5="None">
        <!-- maincpu - starts at 0x0 -->
        <interleave output="16">
            <part name="b90_14.10m" crc="101df9f5" map="01"/>
            <part name="b90_15.9m" crc="e67fd452" map="10"/>
        </interleave>
        <part repeat="0x40000"> FF</part>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="b90_04.7x" crc="ea6150fc" map="0001"/>
            <part name="b90_05.7v" crc="bb52c507" map="0010"/>
            <part name="b90_06.7t" crc="cf5b0252" map="0100"/>
            <part name="b90_07.7r" crc="b98af263" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- gfx2 - starts at 0x180000 -->
        <interleave output="32">
            <part name="b90_11.3a" crc="c33e543c" map="0001"/>
            <part name="b90_10.3c" crc="35fd1092" map="0010"/>
            <part name="b90_09.3d" crc="cf01009e" map="0100"/>
            <part name="b90_08.3f" crc="3404a5e3" map="1000"/>
        </interleave>

        <!-- audiocpu - starts at 0x200000 -->
        <part name="b90_03.11e" crc="4058fa67"/>

        <!-- Total 0x208000 bytes -->
    </rom>
</misterromdescription>
"""

# Hellfire (1P, Checkpoints) alternative MRA (Syl, 2026-12-26): same
# layout as the 2P set in this core (audio at 0x200000, total
# 0x208000); only the program pair and the Cabinet / Allow
# Continue switches differ. Region keeps the fixed TJUMP
# bits 16,17 wiring (Japan default), inherited from the main
# set's correction. Rotation is Horizontal (the main set's
# MRA still says Vertical (CCW), a metadata leftover).
MRA_HELLFIRE1 = (MRA_HELLFIRE
    .replace("<name>Hellfire (2P)</name>",
             "<name>Hellfire (1P, Checkpoints)</name>")
    .replace("<setname>hellfire</setname>",
             "<setname>hellfire1</setname>")
    .replace("<rotation>Vertical (CCW)</rotation>",
             "<rotation>Horizontal</rotation>")
    .replace('<switches default="00,00,00,00,00,00,00,00">',
             '<switches default="01,00,00,00,00,00,00,00">\n'
             '        <dip name="Cabinet" bits="0" '
             'ids="Cocktail,Upright"/>')
    .replace('<dip name="Region" bits="16,17" ids="Japan,USA,Europe,Europe"/>',
             '<dip name="Allow Continue" bits="15" '
             'ids="Yes,No"/>\n'
             '        <dip name="Region" bits="16,17" '
             'ids="Japan,USA,Europe,Europe"/>')
    .replace('zip="hellfire.zip"', 'zip="hellfire1.zip"')
    .replace('<part name="b90_14.10m" crc="101df9f5"',
             '<part name="b90_01.10m" crc="034966d3"')
    .replace('<part name="b90_15.9m" crc="e67fd452"',
             '<part name="b90_02.9m" crc="06dd24c7"'))

# Zero Wing MRA follows the upstream 2P-set MRA; coin ids are the
# USA table only (the upstream ids flatten MAME's
# region-conditional coinage into 7/8 entries for a 2-bit switch,
# which no MRA reader can show), and the fourth button is
# dropped: upstream "Slow Scroll" is a debug feature this core
# does not expose (it also ORs into both Start bits in the game
# logic, pcb 0 branch of toaplan_v1.sv).
MRA_ZEROWING = """<misterromdescription>
    <name>Zero Wing (2P)</name>
    <setname>zerowing</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>1989</year>
    <manufacturer>Toaplan</manufacturer>
    <players>2</players>
    <joystick>8-way</joystick>
    <rotation>Horizontal</rotation>
    <region>USA</region>

    <switches default="00,00,00,00,00,00,00,00">
        <dip name="Flip Screen" bits="1" ids="Off,On"/>
        <dip name="Service Mode" bits="2" ids="Off,On"/>
        <dip name="Demo Sounds" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,1/2,2/1,2/3"/>
        <dip name="Coin B" bits="6,7" ids="1/1,1/2,2/1,2/3"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Bonus Life" bits="10,11" ids="200k 700k 500k+,500k 1500k 1000k+,500k Only,None"/>
        <dip name="Lives" bits="12,13" ids="3,5,4,2"/>
        <dip name="Invincibility" bits="14" ids="Off,On"/>
        <dip name="Region" bits="17" ids="USA,Europe"/>
    </switches>

    <buttons names="Shot,Beam/Bomb,Speed Down,Speed Up,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,L,R,X,Start"/>

    <rom index="1">
        <part>00</part>
    </rom>

    <rom index="0" zip="zerowing.zip" md5="None">
        <!-- maincpu - starts at 0x0 -->
        <interleave output="16">
            <part name="o15-11ii.bin" crc="e697ecb9" map="01"/>
            <part name="o15-12ii.bin" crc="b29ee3ad" map="10"/>
        </interleave>
        <part repeat="0x30000"> FF</part>
        <interleave output="16">
            <part name="o15-09.rom" crc="13764e95" map="01"/>
            <part name="o15-10.rom" crc="351ba71a" map="10"/>
        </interleave>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="o15-05.rom" crc="4e5dd246" map="0001"/>
            <part name="o15-06.rom" crc="c8c6d428" map="0010"/>
            <part name="o15-07.rom" crc="efc40e99" map="0100"/>
            <part name="o15-08.rom" crc="1b019eab" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- gfx2 - starts at 0x180000 -->
        <interleave output="32">
            <part name="o15-03.rom" crc="7f245fd3" map="0001"/>
            <part name="o15-04.rom" crc="0b1a1289" map="0010"/>
            <part name="o15-01.rom" crc="70570e43" map="0100"/>
            <part name="o15-02.rom" crc="724b487f" map="1000"/>
        </interleave>

        <!-- audiocpu - starts at 0x200000 -->
        <part name="o15-13.rom" crc="e7b72383"/>

        <!-- Total 0x208000 bytes -->
    </rom>
</misterromdescription>
"""

# Zero Wing (1P, Checkpoints) alternative MRA: same layout as the 2P
# set in this core (audio at 0x200000, total 0x208000 -- the
# consolidated upstream MRA pads to 0x288000, which this core
# does not use); only the program pair and the Cabinet / Allow
# Continue / Region switches differ. Region defaults to Japan.
MRA_ZEROWING1 = (MRA_ZEROWING
    .replace("<name>Zero Wing (2P)</name>",
             "<name>Zero Wing (1P, Checkpoints)</name>")
    .replace("<setname>zerowing</setname>",
             "<setname>zerowing1</setname>")
    .replace("<region>USA</region>", "<region>Japan</region>")
    .replace('<switches default="00,00,00,00,00,00,00,00">',
             '<switches default="01,00,00,00,00,00,00,00">\n'
             '        <dip name="Cabinet" bits="0" '
             'ids="Cocktail,Upright"/>')
    .replace('<dip name="Region" bits="17" ids="USA,Europe"/>',
             '<dip name="Allow Continue" bits="15" '
             'ids="Yes,No"/>\n'
             '        <dip name="Region" bits="16,17" '
             'ids="Japan,USA,Europe,Europe"/>')
    .replace('zip="zerowing.zip"', 'zip="zerowing1.zip"')
    .replace('<part name="o15-11ii.bin" crc="e697ecb9"',
             '<part name="o15-11.rom" crc="6ff2b9a0"')
    .replace('<part name="o15-12ii.bin" crc="b29ee3ad"',
             '<part name="o15-12.rom" crc="9773e60b"'))

# Fire Shark MRA follows the upstream vimana MRA; the audio part
# is named hd647180_tp-017.8m as in current MAME sets (the
# upstream MRA calls the same CRC hd647180.017), and the fourth
# button is dropped: upstream "Slow Scroll" is a debug feature
# this core does not expose. The audio ROM sits at download
# offset 0x280000, past the gfx2 FF pad, so the assembled ROM is
# 0x288000 bytes.
MRA_FIRESHARK = """<misterromdescription>
    <name>Fire Shark (2P)</name>
    <setname>fireshrk</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>1990</year>
    <manufacturer>Toaplan</manufacturer>
    <players>2</players>
    <joystick>8-way</joystick>
    <rotation>Vertical (CCW)</rotation>
    <region>World</region>

    <switches default="00,00,03,00,00,00,00,00">
        <dip name="Screen Rotation" bits="1" ids="Off,On"/>
        <dip name="Test Mode" bits="2" ids="Off,On"/>
        <dip name="Advertise Sound" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,2/1,3/1,4/1"/>
        <dip name="Coin B" bits="6,7" ids="1/2,1/3,1/4,1/6"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Extend" bits="10,11" ids="70k/200k,50k/150k,100k,None"/>
        <dip name="Hero Counts" bits="12,13" ids="3,5,4,2"/>
        <dip name="Invincibility" bits="14" ids="Off,On"/>
        <dip name="Continue Play" bits="15" ids="Yes,No"/>
        <dip name="Region Notice" bits="16" ids="Yes,No"/>
        <dip name="Region" bits="17,18" ids="USA (Romstar),Europe,USA"/>
    </switches>

    <buttons names="Shot,Bomb,Speed Down,Speed Up,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,L,R,X,Start"/>

    <rom index="1">
        <part>05</part>
    </rom>

    <rom index="0" zip="fireshrk.zip" md5="None">
        <!-- maincpu - starts at 0x0 -->
        <interleave output="16">
            <part name="09.8j" crc="f0c70e6f" map="01"/>
            <part name="10.8l" crc="9d253d77" map="10"/>
        </interleave>
        <part repeat="0x30000"> FF</part>
        <interleave output="16">
            <part name="o17_11ii.7j" crc="6beac378" map="01"/>
            <part name="o17_12ii.7l" crc="6adb6eb5" map="10"/>
        </interleave>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="o17_05.12j" crc="565315f8" map="0001"/>
            <part name="o17_06.13j" crc="95262d4c" map="0010"/>
            <part name="o17_07.12l" crc="4c4b735c" map="0100"/>
            <part name="o17_08.13l" crc="95c6586c" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- gfx2 - starts at 0x180000 -->
        <interleave output="32">
            <part name="o17_01.1d" crc="ea12e491" map="0001"/>
            <part name="o17_02.3d" crc="32a13a9f" map="0010"/>
            <part name="o17_03.5d" crc="68723dc9" map="0100"/>
            <part name="o17_04.7d" crc="fe0ecb13" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- audiocpu - starts at 0x280000 -->
        <part name="hd647180_tp-017.8m" crc="43523032"/>

        <!-- Total 0x288000 bytes -->
    </rom>
</misterromdescription>
"""

def fireshark_mra(name, setname, region, players, variant,
                  main1, main2, pad):
    """Alternative Fire Shark set MRA (Syl's curated four).

    Same layout as MRA_FIRESHARK; only the program parts, the
    pad after the first interleave (Korea program parts are 64K
    instead of 32K, so the pad is 0x20000 instead of 0x30000;
    total size unchanged) and the TJUMP/Cabinet switches differ.
    Part names are the merged fireshrk.zip basenames; readers
    match by CRC.
    """
    switches = {
        "territory": (
            "00,00,03,00,00,00,00,00",
            '<dip name="Region Notice" bits="16,17" '
            'ids="Yes,Yes,Yes,No"/>'),
        "cabinet": (
            "01,00,00,00,00,00,00,00",
            '<dip name="Cabinet" bits="0" ids="Cocktail,Upright"/>'),
    }
    default, extra = switches[variant]
    coin_dips = "" if variant == "cabinet" else """
        <dip name="Coin A" bits="4,5" ids="1/1,2/1,3/1,4/1"/>
        <dip name="Coin B" bits="6,7" ids="1/2,1/3,1/4,1/6"/>"""
    return f"""<misterromdescription>
    <name>{name}</name>
    <setname>{setname}</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>1989</year>
    <manufacturer>Toaplan</manufacturer>
    <players>{players}</players>
    <joystick>8-way</joystick>
    <rotation>Vertical (CCW)</rotation>
    <region>{region}</region>

    <switches default="{default}">{coin_dips}
        <dip name="Screen Rotation" bits="1" ids="Off,On"/>
        <dip name="Test Mode" bits="2" ids="Off,On"/>
        <dip name="Advertise Sound" bits="3" ids="On,Off"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Extend" bits="10,11" ids="70k/200k,50k/150k,100k,None"/>
        <dip name="Hero Counts" bits="12,13" ids="3,5,4,2"/>
        <dip name="Invincibility" bits="14" ids="Off,On"/>
        <dip name="Continue Play" bits="15" ids="Yes,No"/>
        {extra}
    </switches>

    <buttons names="Shot,Bomb,Rapid Shot,-,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,X,Y,R,Start"/>

    <rom index="1">
        <part>05</part>
    </rom>

    <rom index="0" zip="{setname}.zip" md5="None">
        <!-- maincpu - starts at 0x0 -->
        <interleave output="16">
            <part name="{main1[0][0]}" crc="{main1[0][1]}" map="01"/>
            <part name="{main1[1][0]}" crc="{main1[1][1]}" map="10"/>
        </interleave>
        <part repeat="{pad}"> FF</part>
        <interleave output="16">
            <part name="{main2[0][0]}" crc="{main2[0][1]}" map="01"/>
            <part name="{main2[1][0]}" crc="{main2[1][1]}" map="10"/>
        </interleave>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="o17_05.12j" crc="565315f8" map="0001"/>
            <part name="o17_06.13j" crc="95262d4c" map="0010"/>
            <part name="o17_07.12l" crc="4c4b735c" map="0100"/>
            <part name="o17_08.13l" crc="95c6586c" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- gfx2 - starts at 0x180000 -->
        <interleave output="32">
            <part name="o17_01.1d" crc="ea12e491" map="0001"/>
            <part name="o17_02.3d" crc="32a13a9f" map="0010"/>
            <part name="o17_03.5d" crc="68723dc9" map="0100"/>
            <part name="o17_04.7d" crc="fe0ecb13" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- audiocpu - starts at 0x280000 -->
        <part name="hd647180_tp-017.8m" crc="43523032"/>

        <!-- Total 0x288000 bytes -->
    </rom>
</misterromdescription>
"""


# Parent second program pair, shared by every alternative
# except the Same 1P set.
_FS_MAIN2 = [("o17_11ii.7j", "6beac378"), ("o17_12ii.7l", "6adb6eb5")]
MRA_SAMESAME2 = fireshark_mra(
    "Same! Same! Same! (2P set)", "samesame2", "Japan", 2,
    "territory",
    [("o17_09x.8j", "3472e03e"), ("o17_10x.8l", "a3ac49b5")],
    _FS_MAIN2, "0x30000")
MRA_SAMESAME = fireshark_mra(
    "Same! Same! Same! (1P, Checkpoints)", "samesame", "Japan", 1,
    "cabinet",
    [("o17_09.8j", "3f69e437"), ("o17_10.8l", "4e723e0a")],
    [("o17_11.7j", "be07d101"), ("o17_12.7l", "ef698811")],
    "0x30000")
MRA_FIRESHARKD = fireshark_mra(
    "Fire Shark (Korea, set 1, easier)", "fireshrkd", "Korea", 2,
    "territory",
    [("o17_09dyn.8j", "e25eee27"), ("o17_10dyn.8l", "c4c58cf6")],
    _FS_MAIN2, "0x20000")
MRA_FIRESHARKDH = fireshark_mra(
    "Fire Shark (Korea, set 2, harder)", "fireshrkdh", "Korea", 2,
    "territory",
    [("o17_09dyh.8j", "7b4c14dd"), ("o17_10dyh.8l", "a3f159f9")],
    _FS_MAIN2, "0x20000")

# Demon's World MRAs are unpatched: unlike va7deo's released
# MiSTer MRAs (which patch out the TMS32010 protection checks),
# these append the DSP ROM at 0x208000 and let the real DSP run.
# Part names follow Syl's demonwld.zip / current MAME naming.
def demonsworld_mra(name, setname, year, region, variant,
                    main_parts, audio_part):
    if variant == "set12":
        switches = """    <switches default="00,00,01,00,00,00,00,00">
        <dip name="Flip Screen" bits="1" ids="Off,On"/>
        <dip name="Service Mode" bits="2" ids="Off,On"/>
        <dip name="Demo Sounds" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,1/2,2/1,2/3"/>
        <dip name="Coin B" bits="6,7" ids="1/1,1/2,2/1,2/3"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Bonus Life" bits="10,11" ids="30K every 100K,50K and 100K,100K Only,None"/>
        <dip name="Lives" bits="12,13" ids="3,5,2,1"/>
        <dip name="Invincibility" bits="14" ids="Off,On"/>
        <dip name="Region" bits="16" ids="Japan/Taito Corp,Toaplan"/>
    </switches>"""
    else:
        switches = """    <switches default="00,00,02,00,00,00,00,00">
        <dip name="Flip Screen" bits="1" ids="Off,On"/>
        <dip name="Service Mode" bits="2" ids="Off,On"/>
        <dip name="Demo Sounds" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,2/1,3/1,4/1"/>
        <dip name="Coin B" bits="6,7" ids="1/2,1/3,1/4,1/6"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Bonus Life" bits="10,11" ids="30K every 100K,50K and 100K,100K Only,None"/>
        <dip name="Lives" bits="12,13" ids="3,5,2,1"/>
        <dip name="Invincibility" bits="14" ids="Off,On"/>
        <dip name="Region" bits="16,17" ids="Japan/Taito Corp,US/Taito America,World/Taito Japan,US/Toaplan"/>
    </switches>"""
    return f"""<misterromdescription>
    <name>{name}</name>
    <setname>{setname}</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>{year}</year>
    <manufacturer>Toaplan / Taito Corporation</manufacturer>
    <players>2</players>
    <joystick>8-way</joystick>
    <rotation>Horizontal</rotation>
    <region>{region}</region>

{switches}

    <buttons names="Shot,Jump,Rapid Shot,-,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,X,Y,R,Start"/>

    <rom index="1">
        <part>08</part>
    </rom>

    <rom index="0" zip="demonwld.zip" md5="None">
        <!-- maincpu - starts at 0x0, unpatched -->
        <interleave output="16">
            <part name="{main_parts[0][0]}" crc="{main_parts[0][1]}" map="01"/>
            <part name="{main_parts[1][0]}" crc="{main_parts[1][1]}" map="10"/>
        </interleave>
        <part repeat="0x40000"> FF</part>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="rom05" crc="6506c982" map="0001"/>
            <part name="rom07" crc="a3a0d993" map="0010"/>
            <part name="rom06" crc="4fc5e5f3" map="0100"/>
            <part name="rom08" crc="eb53ab09" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- gfx2 - starts at 0x180000 -->
        <interleave output="32">
            <part name="rom01" crc="1b3724e9" map="0001"/>
            <part name="rom02" crc="7b20a44d" map="0010"/>
            <part name="rom03" crc="2cacdcd0" map="0100"/>
            <part name="rom04" crc="76fd3201" map="1000"/>
        </interleave>

        <!-- audiocpu - starts at 0x200000 -->
        <part name="{audio_part[0]}" crc="{audio_part[1]}"/>

        <!-- TMS32010 DSP - starts at 0x208000 -->
        <interleave output="16">
            <part name="dsp_21.bin" crc="2d135376" map="01"/>
            <part name="dsp_22.bin" crc="79389a71" map="10"/>
        </interleave>

        <!-- Total 0x209000 bytes -->
    </rom>
</misterromdescription>
"""


MRA_DEMONSWORLD = demonsworld_mra(
    "Demon's World (Set 1, Western route)", "demonwld", 1990, "World", "set12",
    [("o16-10.v2", "ca8194f3"), ("o16-09.v2", "7baea7ba")],
    ("rom11.v2", "dbe08c85"))
MRA_DEMONSWORLD1 = demonsworld_mra(
    "Demon's World (Set 2, Western route)", "demonwld1", 1990, "World", "set12",
    [("demonwld1/o16n-10.bin", "fc38aeaa"),
     ("demonwld1/o16n-09.bin", "74f66643")],
    ("rom11.v2", "dbe08c85"))
MRA_DEMONSWORLD2 = demonsworld_mra(
    "Demon's World (Set 3, Eastern route)", "demonwld2", 1989, "World", "set345",
    [("demonwld2/o16-10.rom", "036ee46c"),
     ("demonwld2/o16-09.rom", "bed746e3")],
    ("demonwld2/rom11", "397eca1b"))
MRA_DEMONSWORLD3 = demonsworld_mra(
    "Demon's World (Set 4, Eastern route)", "demonwld3", 1989, "World", "set345",
    [("demonwld3/o16-10-2.bin", "84ee5218"),
     ("demonwld3/o16-09-2.bin", "cf474cb2")],
    ("demonwld2/rom11", "397eca1b"))
MRA_DEMONSWORLD4 = demonsworld_mra(
    "Demon's World (Set 5, Eastern route)", "demonwld4", 1989, "World", "set345",
    [("demonwld4/o16-10.bin", "6f7468e0"),
     ("demonwld4/o16-09.bin", "a572f5f7")],
    ("demonwld2/rom11", "397eca1b"))


def vimana_mra(name, setname, region, defaults, main_parts):
    parts = "\n".join(
        f'            <part name="{n}" crc="{c}" map="{m}"/>'
        for n, c, m in main_parts)
    return f"""<misterromdescription>
    <name>{name}</name>
    <setname>{setname}</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>1991</year>
    <manufacturer>Toaplan</manufacturer>
    <players>2</players>
    <joystick>8-way</joystick>
    <rotation>Vertical (CCW)</rotation>
    <region>{region}</region>

    <switches default="{defaults}">
        <dip name="Screen Rotation" bits="1" ids="Off,On"/>
        <dip name="Test Mode" bits="2" ids="Off,On"/>
        <dip name="Advertise Sound" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,2/1,1/2,3/1,2/1,4/1,2/3"/>
        <dip name="Coin B" bits="6,7" ids="1/1,1/2,1/2,1/3,2/1,1/4,2/3,1/6"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Extend" bits="10,11" ids="70k/200k,100k/250k,100k Only,200k Only"/>
        <dip name="Hero Counts" bits="12,13" ids="3,5,4,2"/>
        <dip name="Invincibility" bits="14" ids="Off,On"/>
        <dip name="Continue Play" bits="15" ids="Yes,No"/>
        <dip name="Region" bits="16,17,18,19" ids="Japan,USA,Europe,Hong Kong,Korea,Taiwan,Taiwan,USA,Hong Kong,Blank,Blank,Blank,Blank,Blank,Blank,Japan"/>
    </switches>

    <buttons names="Shot,Bomb,Rapid Shot,-,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,X,Y,R,Start"/>

    <rom index="1">
        <part>06</part>
    </rom>

    <rom index="0" zip="vimana.zip" md5="None">
        <!-- maincpu - starts at 0x0 -->
        <interleave output="16">
{parts}
        </interleave>
        <part repeat="0x40000"> FF</part>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="tp-019_rom6.24f" crc="2886878d" map="0001"/>
            <part name="tp-019_rom5.22f" crc="61a63d7a" map="0010"/>
            <part name="tp-019_rom4.20f" crc="b0515768" map="0100"/>
            <part name="tp-019_rom3.18f" crc="0b539131" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- gfx2 - starts at 0x180000 -->
        <interleave output="32">
            <part name="tp-019_rom1.20a" crc="cdde26cd" map="0021"/>
            <part name="tp-019_rom2.20b" crc="1dbfc118" map="2100"/>
        </interleave>

        <!-- audiocpu - starts at 0x280000 -->
        <part name="hd647180_tp-019.4m" crc="41a97ebe"/>

        <!-- Total 0x288000 bytes - 2592 kBytes -->
    </rom>
</misterromdescription>
"""

MRA_VIMANA = vimana_mra(
    "Vimana (World)", "vimana", "World",
    "00,00,02,00,00,00,00,00",
    [("tp-019_07a.12h", "5a4bf73e", "01"),
     ("tp-019-08a.12k", "03ba27e8", "10")])
MRA_VIMANAJ = vimana_mra(
    "Vimana (JP)", "vimanaj", "Japan",
    "00,00,00,00,00,00,00,00",
    [("vimanaj/tp-019_07.12h", "1efaea84", "01"),
     ("vimanaj/tp-019_08.12k", "e45b7def", "10")])
MRA_VIMANAN = vimana_mra(
    "Vimana (World, set 2)", "vimanan", "World",
    "00,00,02,00,00,00,00,00",
    [("vimanan/tp-019_07.12h", "78888ff2", "01"),
     ("vimanan/tp-019_08.12k", "6cd2dc3c", "10")])

MRA_RALLYBIKE = """<misterromdescription>
    <name>Rally Bike / Dash Yarou</name>
    <setname>rallybik</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>1988</year>
    <manufacturer>Toaplan / Taito Corporation</manufacturer>
    <players>2</players>
    <joystick>8-way</joystick>
    <rotation>Vertical (CCW)</rotation>
    <region>Japan</region>

    <switches default="01,00,00,00,00,00,00,00">
        <dip name="Table Type" bits="0" ids="Cocktail,Upright"/>
        <dip name="Screen Rotation" bits="1" ids="Off,On"/>
        <dip name="Test Mode" bits="2" ids="Off,On"/>
        <dip name="Advertise Sounds" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,2/1,1/2,3/1,2/1,4/1,2/3"/>
        <dip name="Coin B" bits="6,7" ids="1/1,1/2,1/2,1/3,2/1,1/4,2/3,1/6"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Region" bits="12,13" ids="Japan,USA (Taito America),Europe,USA (Romstar)"/>
        <dip name="Dip-Switch Display" bits="14" ids="Off,On"/>
        <dip name="Continue Play" bits="15" ids="Yes,No"/>
    </switches>

    <buttons names="Accelerator,Brake,-,-,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,X,Y,R,Start"/>

    <rom index="1">
        <part>07</part>
    </rom>

    <rom index="0" zip="rallybik.zip" md5="None">
        <!-- maincpu - starts at 0x0 -->
        <interleave output="16">
            <part name="b45-02.rom" crc="383386d7" map="01"/>
            <part name="b45-01.rom" crc="7602f6a7" map="10"/>
        </interleave>
        <part repeat="0x30000"> FF</part>
        <interleave output="16">
            <part name="b45-04.rom" crc="e9b005b1" map="01"/>
            <part name="b45-03.rom" crc="555344ce" map="10"/>
        </interleave>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="b45-09.bin" crc="1dc7b010" map="0001"/>
            <part name="b45-08.bin" crc="fab661ba" map="0010"/>
            <part name="b45-07.bin" crc="cd3748b4" map="0100"/>
            <part name="b45-06.bin" crc="144b085c" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- scu sprite planes - starts at 0x180000. Interleaved
             here (upstream va7deo rallybike keeps them sequential
             into BRAM; this core fetches sprites from SDRAM, so
             one 32-bit word must carry all four planes) -->
        <interleave output="32">
            <part name="b45-11.rom" crc="0d56e8bb" map="0001"/>
            <part name="b45-10.rom" crc="dbb7c57e" map="0010"/>
            <part name="b45-12.rom" crc="cf5aae4e" map="0100"/>
            <part name="b45-13.rom" crc="1683b07c" map="1000"/>
        </interleave>
        <part repeat="0x40000"> FF</part>

        <!-- audiocpu - starts at 0x200000 -->
        <part name="b45-05.rom" crc="10814601"/>

        <!-- Total 0x204000 bytes - 2064 kBytes -->
    </rom>
</misterromdescription>
"""

VIDEO = {
    "video": {
        "magic": "APF_VER_1",
        "scaler_modes": [
            {"width": w, "height": h, "aspect_w": 4, "aspect_h": 3,
             "rotation": r, "mirror": 0}
            for (w, h, r) in [(320, 240, 0), (320, 240, 270),
                              (320, 240, 90), (304, 240, 0),
                              (320, 224, 270), (320, 224, 90),
                              (288, 240, 0), (320, 208, 270)]
        ],
        "display_modes": [{"id": i} for i in
                          ("0x10", "0x20", "0x30", "0x40", "0xE0", "0xE1")],
    }
}

INPUT = {
    "input": {
        "magic": "APF_VER_1",
        "controllers": [{
            "type": "default",
            "mappings": [
                {"id": 0, "name": "Shot", "key": "pad_btn_b"},
                {"id": 1, "name": "Bomb", "key": "pad_btn_a"},
                {"id": 2, "name": "Coin", "key": "pad_btn_select"},
                {"id": 3, "name": "Start", "key": "pad_btn_start"},
                {"id": 4, "name": "Pause", "key": "pad_trig_r"},
            ],
        }],
    }
}

def speed_input(second):
    """Speed games: L/R step the speed live (no menu
    setting, Original at launch) and X
    pauses (Syl, 2027-01-01). X is free in Truxton, Fire
    Shark, Zero Wing and Hellfire. Coin/Start stay declared
    for docked pad 2. Button map 0xF25401 routes the keys
    B/A/L/R/X to joystick bits 4/5/6/7/8.

    Fresh ids 7-11 for Speed Down/Up, Pause, Coin and Start
    (candidate3, Syl hardware 2027-01-01): candidate2 reused
    ids 2/3/4/5/6, and PocketOS persists a per-id button
    remap, so Syl's saved bindings (id 2 Select, id 3 Start,
    id 4 R, from the pre-speed layout) silently overrode the
    new L/R/X defaults -- R paused and L/R never stepped the
    speed, although Controls showed Pause on X. Ids 0-6 have
    all been used by this core (Shot/Bomb keep 0/1, meaning
    unchanged); 7-11 have never been used, so no saved remap
    can hijack them and the preset keys apply. Keys and the
    button map are unchanged: the map routes by key bit
    (L/R/X), not by id."""
    return {"input": {"magic": "APF_VER_1", "controllers": [{
        "type": "default", "mappings": [
            {"id": 0, "name": "Shot", "key": "pad_btn_b"},
            {"id": 1, "name": second, "key": "pad_btn_a"},
            {"id": 7, "name": "Speed Down", "key": "pad_trig_l"},
            {"id": 8, "name": "Speed Up", "key": "pad_trig_r"},
            {"id": 9, "name": "Pause", "key": "pad_btn_x"},
            {"id": 10, "name": "Coin", "key": "pad_btn_select"},
            {"id": 11, "name": "Start", "key": "pad_btn_start"},
        ]}]}}

INPUT_SPEED = speed_input("Bomb")
INPUT_HELLFIRE_SPEED = speed_input("Shot Direction")
INPUT_ZEROWING_SPEED = speed_input("Beam/Bomb")

# The core input.json above is shared by every game (Shot/Bomb);
# the per-instance Input preset carries Hellfire's and Zero
# Wing's second button names, Shot Direction and Beam/Bomb on A,
# with the same physical mapping (button map 0xF5FF01 in every
# instance: Shot on B, second button on A, Pause on R). Turbo Shot pulses
# Shot only, never Direction or Beam/Bomb.
INPUT_RALLYBIKE = {
    "input": {
        "magic": "APF_VER_1",
        "controllers": [{
            "type": "default",
            "mappings": [
                {"id": 0, "name": "Accelerator", "key": "pad_btn_b"},
                {"id": 1, "name": "Brake", "key": "pad_btn_a"},
                {"id": 2, "name": "Coin", "key": "pad_btn_select"},
                {"id": 3, "name": "Start", "key": "pad_btn_start"},
                {"id": 4, "name": "Pause", "key": "pad_trig_r"},
            ],
        }],
    }
}

INPUT_HELLFIRE = {
    "input": {
        "magic": "APF_VER_1",
        "controllers": [{
            "type": "default",
            "mappings": [
                {"id": 0, "name": "Shot", "key": "pad_btn_b"},
                {"id": 1, "name": "Shot Direction", "key": "pad_btn_a"},
                {"id": 2, "name": "Coin", "key": "pad_btn_select"},
                {"id": 3, "name": "Start", "key": "pad_btn_start"},
                {"id": 4, "name": "Pause", "key": "pad_trig_r"},
            ],
        }],
    }
}


INPUT_ZEROWING = {
    "input": {
        "magic": "APF_VER_1",
        "controllers": [{
            "type": "default",
            "mappings": [
                {"id": 0, "name": "Shot", "key": "pad_btn_b"},
                {"id": 1, "name": "Beam/Bomb", "key": "pad_btn_a"},
                {"id": 2, "name": "Coin", "key": "pad_btn_select"},
                {"id": 3, "name": "Start", "key": "pad_btn_start"},
                {"id": 4, "name": "Pause", "key": "pad_trig_r"},
            ],
        }],
    }
}

# Vimana: Shot B stays tap-or-hold (twin shot / charge shot),
# so rapid fire is its own button, Rapid Shot on X, pulsed in
# the top level; no Turbo Shot setting (Syl, 2026-12-25).
INPUT_VIMANA = {
    "input": {
        "magic": "APF_VER_1",
        "controllers": [{
            "type": "default",
            "mappings": [
                {"id": 0, "name": "Shot", "key": "pad_btn_b"},
                {"id": 1, "name": "Bomb", "key": "pad_btn_a"},
                {"id": 2, "name": "Rapid Shot", "key": "pad_btn_x"},
                {"id": 3, "name": "Coin", "key": "pad_btn_select"},
                {"id": 4, "name": "Start", "key": "pad_btn_start"},
                {"id": 5, "name": "Pause", "key": "pad_trig_r"},
            ],
        }],
    }
}

# Demon's World has three action buttons: Shot on B, Jump on A,
# Rapid Shot on X (button map 0x5FF201 in its instances). Coin and
# Start keep ids 3/4 here so the third action button has id 2.
INPUT_DEMONSWORLD = {
    "input": {
        "magic": "APF_VER_1",
        "controllers": [{
            "type": "default",
            "mappings": [
                {"id": 0, "name": "Shot", "key": "pad_btn_b"},
                {"id": 1, "name": "Jump", "key": "pad_btn_a"},
                {"id": 2, "name": "Rapid Shot", "key": "pad_btn_x"},
                {"id": 3, "name": "Coin", "key": "pad_btn_select"},
                {"id": 4, "name": "Start", "key": "pad_btn_start"},
                {"id": 5, "name": "Pause", "key": "pad_trig_r"},
            ],
        }],
    }
}

def check_input_mappings():
    # Turbo Shot pulses joystick bit 4 only (truxton_turbo_gate,
    # sim/tb_turbo_gate.v): bit 4 is input id 0 and must stay
    # Shot on B in every game, with the second button (Bomb,
    # Shot Direction, Beam/Bomb, Jump) on id 1 / A, never pulsed
    # (Syl, 2026-12-25). Demon's World Rapid Shot stays on X.
    for inp, second in ((INPUT, "Bomb"),
                        (INPUT_HELLFIRE, "Shot Direction"),
                        (INPUT_ZEROWING, "Beam/Bomb"),
                        (INPUT_VIMANA, "Bomb"),
                        (INPUT_DEMONSWORLD, "Jump"),
                        (INPUT_SPEED, "Bomb"),
                        (INPUT_HELLFIRE_SPEED, "Shot Direction"),
                        (INPUT_ZEROWING_SPEED, "Beam/Bomb")):
        maps = inp["input"]["controllers"][0]["mappings"]
        by_id = {m["id"]: m for m in maps}
        if (by_id[0]["name"] != "Shot"
                or by_id[0]["key"] != "pad_btn_b"
                or by_id[1]["name"] != second
                or by_id[1]["key"] != "pad_btn_a"):
            sys.exit(f"input mapping must keep Shot on B (id 0) "
                     f"and {second} on A (id 1): {maps}")
    # Pause on R in non-speed games; Pause on X in speed
    # games so L/R step the speed live (Syl, 2027-01-01).
    # Coin and Start must stay declared too, or PocketOS does
    # not route docked pad 2 Select/Start (Bomberman lesson).
    for inp, pause_id in ((INPUT, 4), (INPUT_RALLYBIKE, 4),
                          (INPUT_VIMANA, 5),
                          (INPUT_DEMONSWORLD, 5)):
        m = {x["id"]: x for x in
             inp["input"]["controllers"][0]["mappings"]}
        names = {x["name"]: x["key"] for x in m.values()}
        if (m[pause_id]["name"] != "Pause"
                or m[pause_id]["key"] != "pad_trig_r"
                or names.get("Coin") != "pad_btn_select"
                or names.get("Start") != "pad_btn_start"):
            sys.exit(f"Pause must be on R (id {pause_id}) with "
                     f"Coin/Start declared: {m}")
    for inp in (INPUT_SPEED, INPUT_HELLFIRE_SPEED,
                INPUT_ZEROWING_SPEED):
        m = {x["id"]: x for x in
             inp["input"]["controllers"][0]["mappings"]}
        names = {x["name"]: x["key"] for x in m.values()}
        # Fresh ids 7-11 (candidate3): ids 2-6 carry saved
        # per-id remaps from the pre-speed/candidate2 layouts
        # and must never come back in speed games, or the
        # saved Select/Start/R bindings override L/R/X again
        # (Syl hardware, 2027-01-01).
        ids = {x["name"]: x["id"] for x in m.values()}
        if (names.get("Speed Down") != "pad_trig_l"
                or names.get("Speed Up") != "pad_trig_r"
                or names.get("Pause") != "pad_btn_x"
                or names.get("Coin") != "pad_btn_select"
                or names.get("Start") != "pad_btn_start"
                or ids.get("Speed Down") != 7
                or ids.get("Speed Up") != 8
                or ids.get("Pause") != 9
                or ids.get("Coin") != 10
                or ids.get("Start") != 11):
            sys.exit(f"speed input must be L/R/X with Coin/Start "
                     f"on fresh ids 7-11: {m}")
    for inp, game in ((INPUT_DEMONSWORLD, "Demon's World"),
                      (INPUT_VIMANA, "Vimana")):
        m = {x["id"]: x for x in
             inp["input"]["controllers"][0]["mappings"]}
        if m[2]["name"] != "Rapid Shot" or m[2]["key"] != "pad_btn_x":
            sys.exit(f"{game} Rapid Shot must stay on X: {m}")

def main():
    check_input_mappings()
    ap = argparse.ArgumentParser()
    ap.add_argument("--rbf", required=True)
    ap.add_argument("--icon", required=True)
    ap.add_argument("--platform-image")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    with open(args.rbf, "rb") as f:
        quartus_rbf = f.read()
    # APF RBF_R conversion: reverse the bits of every byte. Guard on
    # the sync pattern so a plain rename (or a double conversion of an
    # already-converted file) cannot slip through: the raw Quartus
    # stream has 6a6a6a6a after the 0xFF padding, the RBF_R 56565656.
    rev = bytes(int("{:08b}".format(i)[::-1], 2) for i in range(256))
    rbf = quartus_rbf.translate(rev)
    if b"\x56\x56\x56\x56" not in rbf[:512]:
        sys.exit("bitstream sync pattern missing after bit reversal; "
                 "is --rbf a raw Quartus .rbf?")
    if b"\x6a\x6a\x6a\x6a" in rbf[:512]:
        sys.exit("bitstream still carries the raw Quartus sync pattern")
    with open(args.icon, "rb") as f:
        icon = f.read()
    if len(icon) != 2592:
        sys.exit(f"icon.bin must be 2592 bytes, got {len(icon)}")
    platform_image = None
    if args.platform_image:
        with open(args.platform_image, "rb") as f:
            platform_image = f.read()
        if len(platform_image) != 171930:
            sys.exit("platform image must be 171930 bytes, got "
                     f"{len(platform_image)}")
    bitstream_name = "toaplan1.rbf_r"
    assert len(bitstream_name) <= 15

    core_json = {"core": {
        "magic": "APF_VER_1",
        "metadata": {
            "platform_ids": [PLATFORM], "shortname": "Toaplan V1",
            "description": "Toaplan V1 arcade games for the "
                           "Analogue Pocket, with quality-of-life "
                           "options inspired by the modern "
                           "re-releases. Beta.",
            "author": "syltendo",
            "url": "https://github.com/syltendo/openfpga-toaplan-v1",
            "version": VERSION, "date_release": DATE,
        },
        "framework": {
            "target_product": "Analogue Pocket", "version_required": "1.1",
            "sleep_supported": False,
            "dock": {"supported": True, "analog_output": False},
            "hardware": {"link_port": False, "cartridge_adapter": 0},
        },
        "cores": [{"name": "Toaplan V1", "id": 0,
                   "filename": bitstream_name}],
    }}
    data_json = {"data": {"magic": "APF_VER_1", "data_slots": [
        {"name": "Game", "id": 0, "required": True,
         "parameters": "0x113", "extensions": ["json"], "address": "",
         "nonvolatile": False},
        {"name": "Load Game", "id": 1, "required": True,
         "parameters": "0x108", "extensions": ["rom"],
         "address": "0x00000000", "nonvolatile": False},
        {"name": "CRT config", "id": 18, "required": False,
         "parameters": "0x1000000", "filename": "crtcfg.bin",
         "extensions": ["bin"], "address": "0x00000000",
         "nonvolatile": False},
    ]}}

    def instance(rom, mod, button_map="0xF5FF01"):
        return {"instance": {
            "magic": "APF_VER_1",
            "variant_select": {"id": 0, "select": False},
            "data_path": "",
            "data_slots": [{"id": 1, "filename": rom}],
            "memory_writes": [
                # MOD: vertical screen (bit 0) + dipflip_xor
                # (bit 2, rotation sense: without it the upright
                # image is upside down, hardware 2026-12-24) +
                # game id in bits 7:4 (see truxton_adapter.v),
                # unity game volume in bits 15:8. Hellfire,
                # Zero Wing and Demon's World are horizontal,
                # so neither bit 0 nor bit 2 is set: Truxton
                # 0x8045, Out Zone 0x8025, Fire Shark 0x8055,
                # Hellfire 0x8030, Zero Wing 0x8000, Demon's
                # World 0x8080 (pcb in bits 7:4).
                {"address": "0xf9000000", "data": mod},
                # Button map: Shot on B, second button on A
                # (Bomb, Shot Direction in Hellfire, Beam/Bomb
                # in Zero Wing, Jump in Demon's World, which
                # adds Rapid Shot on X via 0x5FF201).
                {"address": "0xfc000000", "data": button_map},
            ],
        }}

    # name, rom, MOD (pcb id in bits 7:4), MRA, preset builder,
    # Input preset (button names are per instance; the shared
    # core input.json keeps Shot/Bomb), subdirectory, button map
    games = [
        # Menu names use " - " (Syl, 2026-12-26): U+2215
        # DIVISION SLASH does not render in the PocketOS font,
        # and a real "/" in the instance filename would make
        # a subfolder. Same for Rally Bike - Dash Yarou when
        # it returns after v0.1.0.
        ("Truxton - Tatsujin", "truxton.rom", "0x8045", MRA,
         truxton_preset, INPUT_SPEED, "", "0xF25401"),
        ("Out Zone", "outzone.rom", "0x8025", MRA_OUTZONE,
         outzone_preset, INPUT, ""),
        ("Hellfire (2P)", "hellfire.rom", "0x8030", MRA_HELLFIRE,
         hellfire_preset, INPUT_HELLFIRE_SPEED, "", "0xF25401"),
        ("Fire Shark (2P)", "fireshrk.rom", "0x8055", MRA_FIRESHARK,
         fireshark_preset, INPUT_SPEED, "", "0xF25401"),
        ("Zero Wing (2P)", "zerowing.rom", "0x8000", MRA_ZEROWING,
         zerowing_preset, INPUT_ZEROWING_SPEED, "", "0xF25401"),
        # Zero Wing (1P, Checkpoints) alternative (Syl, 2026-12-25):
        # same MOD 0x8000, mirrored presets under
        # _alternatives/ like the Fire Shark alternatives.
        # MOD bit 3 (0x8008) flags the 1P set's different RAM
        # layout for the Start Stage/Loop substitution
        # (zerowing_stage), like Same! Same! Same! (1P, Checkpoints).
        ("Zero Wing (1P, Checkpoints)", "zerowing1.rom", "0x8008",
         MRA_ZEROWING1,
         lambda: zerowing_preset("1p"), INPUT_ZEROWING_SPEED,
         "_alternatives/", "0xF25401"),
        # Out Zone (Harder) alternative (Syl, 2026-12-26):
        # same MOD 0x8025 and preset as the main set (same
        # RAM layout and start handler, so Turbo Shot,
        # Invincibility, Start Stage/Loop and Pause all ride
        # along), mirrored presets under _alternatives/.
        ("Out Zone (Harder)", "outzoneh.rom", "0x8025",
         MRA_OUTZONEH, outzone_preset, INPUT,
         "_alternatives/"),
        # Hellfire (1P, Checkpoints) alternative (Syl, 2026-12-26):
        # alternating players; MOD bit 3 (0x8038) flags the
        # 1P set's different RAM layout for the Start
        # Stage/Loop substitution (hellfire_stage), like
        # Zero Wing (1P, Checkpoints).
        ("Hellfire (1P, Checkpoints)", "hellfire1.rom", "0x8038",
         MRA_HELLFIRE1,
         lambda: hellfire_preset("1p"), INPUT_HELLFIRE_SPEED,
         "_alternatives/", "0xF25401"),
        # Fire Shark alternatives (Syl's curated four,
        # 2026-12-24): same MOD 0x8055, mirrored presets under
        # _alternatives/ like Salamander's version J.
        ("Same! Same! Same! (2P)", "samesame2.rom", "0x8055",
         MRA_SAMESAME2,
         lambda: fireshark_preset("territory"), INPUT_SPEED,
         "_alternatives/", "0xF25401"),
        # MOD bit 3 (0x805d) flags the 1P set for the smart-
        # Turbo red-weapon snoop: its player struct sits at a
        # different RAM address (see truxton_adapter.v).
        ("Same! Same! Same! (1P, Checkpoints)", "samesame.rom", "0x805d",
         MRA_SAMESAME,
         lambda: fireshark_preset("cabinet"), INPUT_SPEED,
         "_alternatives/", "0xF25401"),
        ("Fire Shark (Korea, easier)", "fireshrkd.rom", "0x8055",
         MRA_FIRESHARKD,
         lambda: fireshark_preset("territory"), INPUT_SPEED,
         "_alternatives/", "0xF25401"),
        ("Fire Shark (Korea, harder)", "fireshrkdh.rom", "0x8055",
         MRA_FIRESHARKDH,
         lambda: fireshark_preset("territory"), INPUT_SPEED,
         "_alternatives/", "0xF25401"),
        # Demon's World (pcb 8, MOD 0x8080): Set 1 primary,
        # Sets 2-5 alternatives (Sets 3-5 MOD 0x8088, bit 3
        # flags their start-handler stores for Start Stage).
        # Set 6 is built in simulation research but not
        # packaged until Syl curates it.
        ("Demon's World (Set 1, Western route)", "demonwld.rom", "0x8080",
         MRA_DEMONSWORLD,
         lambda: demonsworld_preset("set12"), INPUT_DEMONSWORLD,
         "", "0x5FF201"),
        ("Demon's World (Set 2, Western route)", "demonwld1.rom", "0x8080",
         MRA_DEMONSWORLD1,
         lambda: demonsworld_preset("set12"), INPUT_DEMONSWORLD,
         "_alternatives/", "0x5FF201"),
        ("Demon's World (Set 3, Eastern route)", "demonwld2.rom", "0x8088",
         MRA_DEMONSWORLD2,
         lambda: demonsworld_preset("set345"), INPUT_DEMONSWORLD,
         "_alternatives/", "0x5FF201"),
        ("Demon's World (Set 4, Eastern route)", "demonwld3.rom", "0x8088",
         MRA_DEMONSWORLD3,
         lambda: demonsworld_preset("set345"), INPUT_DEMONSWORLD,
         "_alternatives/", "0x5FF201"),
        ("Demon's World (Set 5, Eastern route)", "demonwld4.rom", "0x8088",
         MRA_DEMONSWORLD4,
         lambda: demonsworld_preset("set345"), INPUT_DEMONSWORLD,
         "_alternatives/", "0x5FF201"),
        # Vimana (pcb 6, MOD 0x8065, vertical): Vimana (World)
        # primary, Vimana (JP) alternative; World set 2 is a
        # near-identical revision and stays out (curated).
        ("Vimana (World)", "vimana.rom", "0x8065", MRA_VIMANA,
         vimana_preset, INPUT_VIMANA, "", "0x5FF201"),
        ("Vimana (JP)", "vimanaj.rom", "0x8065", MRA_VIMANAJ,
         lambda: vimana_preset(0), INPUT_VIMANA, "_alternatives/",
         "0x5FF201"),
        # Rally Bike (pcb 7, MOD 0x8075, vertical): omitted
        # from v0.1.0 while its sprite colours were wrong on
        # hardware; returns in this candidate with the sprite
        # plane-order fix (Syl overnight 2026-12-26).
        ("Rally Bike - Dash Yarou", "rallybik.rom", "0x8075",
         MRA_RALLYBIKE, rallybike_preset, INPUT_RALLYBIKE, ""),
    ]
    platform_json = {"platform": {"category": "Arcade Multi",
                                  "name": "Toaplan V1", "year": 1988,
                                  "manufacturer": "Toaplan"}}
    empty_interact = {"interact": {"magic": "APF_VER_1",
                                   "variables": [], "messages": None}}
    variants = {"variants": {"magic": "APF_VER_1", "variant_list": []}}
    audio = {"audio": {"magic": "APF_VER_1"}}
    readme_common = (
        "Place the game ROMs in this folder "
        "(Assets/toaplan1/common/).\n"
        "Build them from your own zips with the MRAs next to the\n"
        "instance JSONs: truxton.rom 2,113,536 bytes (0x204000),\n"
        "outzone.rom and outzoneh.rom 2,129,920 bytes\n"
        "(0x208000) each,\n"
        "hellfire.rom and hellfire1.rom 2,129,920 bytes\n"
        "(0x208000) each,\n"
        "zerowing.rom and zerowing1.rom 2,129,920 bytes\n"
        "(0x208000) each,\n"
        "fireshrk.rom 2,654,208 bytes (0x288000), and the Fire\n"
        "Shark alternatives samesame2.rom, samesame.rom,\n"
        "fireshrkd.rom, fireshrkdh.rom,\n"
        "2,654,208 bytes each, and Demon's World demonwld.rom,\n"
        "demonwld1.rom, demonwld2.rom, demonwld3.rom,\n"
        "demonwld4.rom, 2,134,016 bytes each (0x209000,\n"
        "including the TMS32010 DSP ROM), and Vimana\n"
        "vimana.rom and vimanaj.rom, 2,654,208 bytes each\n"
        "(0x288000), and Rally Bike rallybik.rom, 2,113,536\n"
        "bytes (0x204000).\n"
        "No ROM is included in this package.\n")
    license_text = (
        "Toaplan V1 Pocket core.\n\n"
        "Free software under the GNU General Public License,\n"
        "version 3 or later. Based on Erin Olafson's (va7deo)\n"
        "MiSTer Toaplan V1 core (zerowing) and Jotego's jtframe\n"
        "framework. Third-party components keep their own\n"
        "licences (OPL2 LGPLv3+, T80 BSD-style, IKA32010\n"
        "BSD-2-Clause). Full licence text and notices:\n"
        "https://github.com/syltendo/openfpga-toaplan-v1\n\n"
        "The platform image is by dyreschlock, used with his\n"
        "permission and credited to him; it is not covered by\n"
        "the licence above. No game ROMs are included.\n")

    # Short About (Syl, 2026-12-28): no version number, ends
    # simply Beta, no ROM-building or button inventory.
    info_text = (
        "Eight Toaplan V1 arcade games: Truxton, Out Zone, "
        "Hellfire, Fire Shark, Zero Wing, Demon's World, "
        "Vimana and Rally Bike, plus alternatives. No ROMs "
        "are included.\n\n"
        "Core Settings include, depending on the game, "
        "Weapon Assist, Auto Bomb, Hitbox, Orientation, "
        "and Start Stage / Start Loop.\n\n"
        "Based on Erin Olafson's (va7deo) MiSTer core, "
        "built on Jotego's jtframe. Platform banner by "
        "dyreschlock. Pocket port by syltendo.\n\n"
        "Beta\n")

    files = {
        f"Assets/{PLATFORM}/common/README": readme_common.encode(),
        f"Cores/{CORE}/LICENSE": license_text.encode(),
        f"Cores/{CORE}/audio.json": dumps(audio).encode(),
        f"Cores/{CORE}/{bitstream_name}": rbf,
        f"Cores/{CORE}/core.json": dumps(core_json).encode(),
        f"Cores/{CORE}/data.json": dumps(data_json).encode(),
        f"Cores/{CORE}/icon.bin": icon,
        f"Cores/{CORE}/info.txt": info_text.encode(),
        f"Cores/{CORE}/input.json": dumps(INPUT).encode(),
        f"Cores/{CORE}/interact.json": dumps(empty_interact).encode(),
        f"Cores/{CORE}/variants.json": dumps(variants).encode(),
        f"Cores/{CORE}/video.json": dumps(VIDEO).encode(),
        f"Platforms/{PLATFORM}.json": dumps(platform_json).encode(),
    }
    if platform_image is not None:
        files[f"Platforms/_images/{PLATFORM}.bin"] = platform_image
    for game in games:
        name, rom, mod, mra, preset_fn, input_preset, sub = game[:7]
        button_map = game[7] if len(game) > 7 else "0xF5FF01"
        files[f"Assets/{PLATFORM}/{CORE}/{sub}{name}.json"] = \
            dumps(instance(rom, mod, button_map)).encode()
        files[f"Assets/{PLATFORM}/{CORE}/{sub}{name}.mra"] = \
            mra.encode()
        files[f"Presets/{CORE}/Input/{PLATFORM}/{CORE}/{sub}{name}.json"] = \
            dumps(input_preset).encode()
        files[f"Presets/{CORE}/Interact/{PLATFORM}/{CORE}/{sub}{name}.json"] = \
            dumps(preset_fn()).encode()
    for name, blob in files.items():
        if name.endswith(".rom"):
            sys.exit(f"refusing to ship ROM: {name}")
        if name.endswith(".json"):
            json.loads(blob)  # validate
        if name.endswith(".mra"):
            ET.fromstring(blob)  # validate
    # Speed games, class-wide and by name (Syl hardware
    # 2027-01-01/02: Truxton AND Fire Shark X inactive, R
    # still paused -- the 2027-01-01 install never wrote the
    # instance JSONs/Input presets, so the card kept the old
    # 0xF5FF01 map). Every one of the 10 speed versions must
    # carry button map 0xF25401 in its instance JSON (B/A/L/
    # R/X -> joystick bits 4/5/6/7/8) and the fresh-id Input
    # preset (7 Speed Down L, 8 Speed Up R, 9 Pause X,
    # 10 Coin, 11 Start), and no Ship/Plane Speed menu
    # setting. Asserted here from the packaged bytes, by
    # name, so a dropped alternative fails the build.
    speed_games = [
        ("Truxton - Tatsujin", "", "Bomb"),
        ("Hellfire (2P)", "", "Shot Direction"),
        ("Fire Shark (2P)", "", "Bomb"),
        ("Zero Wing (2P)", "", "Beam/Bomb"),
        ("Zero Wing (1P, Checkpoints)", "_alternatives/",
         "Beam/Bomb"),
        ("Hellfire (1P, Checkpoints)", "_alternatives/",
         "Shot Direction"),
        ("Same! Same! Same! (2P)", "_alternatives/", "Bomb"),
        ("Same! Same! Same! (1P, Checkpoints)",
         "_alternatives/", "Bomb"),
        ("Fire Shark (Korea, easier)", "_alternatives/", "Bomb"),
        ("Fire Shark (Korea, harder)", "_alternatives/", "Bomb"),
    ]
    speed_paths = set()
    for name, sub, second in speed_games:
        inst_path = f"Assets/{PLATFORM}/{CORE}/{sub}{name}.json"
        speed_paths.add(inst_path)
        inst = json.loads(files[inst_path])["instance"]
        writes = {w["address"]: w["data"]
                  for w in inst["memory_writes"]}
        if writes.get("0xfc000000") != "0xF25401":
            sys.exit(f"speed instance must carry button map "
                     f"0xF25401: {inst_path} has "
                     f"{writes.get('0xfc000000')}")
        inp = json.loads(files[
            f"Presets/{CORE}/Input/{PLATFORM}/{CORE}/"
            f"{sub}{name}.json"])
        maps = {m["name"]: (m["id"], m["key"]) for m in
                inp["input"]["controllers"][0]["mappings"]}
        expect = {"Shot": (0, "pad_btn_b"),
                  second: (1, "pad_btn_a"),
                  "Speed Down": (7, "pad_trig_l"),
                  "Speed Up": (8, "pad_trig_r"),
                  "Pause": (9, "pad_btn_x"),
                  "Coin": (10, "pad_btn_select"),
                  "Start": (11, "pad_btn_start")}
        if maps != expect:
            sys.exit(f"speed Input preset must be fresh ids "
                     f"7-11 L/R/X: {name} has {maps}")
        inter = files[f"Presets/{CORE}/Interact/{PLATFORM}/"
                      f"{CORE}/{sub}{name}.json"]
        if b"Ship Speed" in inter or b"Plane Speed" in inter:
            sys.exit(f"speed Interact preset must not carry a "
                     f"Ship/Plane Speed setting: {name}")
        variables = json.loads(inter)["interact"]["variables"]
        if any(v["id"] == 28 for v in variables):
            sys.exit(f"orphan speed setting id 28 in {name}")
    # Exactly those 10 instances carry 0xF25401; every other
    # game keeps its map (Vimana/Demon's World 0x5FF201 with
    # Rapid Shot X + Pause R, Out Zone/Rally Bike 0xF5FF01
    # with Pause R), checked from the packaged bytes too.
    for game in games:
        name, sub = game[0], game[6]
        inst_path = f"Assets/{PLATFORM}/{CORE}/{sub}{name}.json"
        inst = json.loads(files[inst_path])["instance"]
        writes = {w["address"]: w["data"]
                  for w in inst["memory_writes"]}
        if inst_path in speed_paths:
            continue
        expect_map = ("0x5FF201" if name.startswith(
            ("Vimana", "Demon's World")) else "0xF5FF01")
        if writes.get("0xfc000000") != expect_map:
            sys.exit(f"non-speed instance map changed: "
                     f"{inst_path} has "
                     f"{writes.get('0xfc000000')}, "
                     f"want {expect_map}")
        inp = json.loads(files[
            f"Presets/{CORE}/Input/{PLATFORM}/{CORE}/"
            f"{sub}{name}.json"])
        maps = {m["name"]: (m["id"], m["key"]) for m in
                inp["input"]["controllers"][0]["mappings"]}
        if maps.get("Pause", (None, None))[1] != "pad_trig_r":
            sys.exit(f"non-speed Pause must stay on R: {name}")
        if name.startswith(("Vimana", "Demon's World")) and \
                maps.get("Rapid Shot") != (2, "pad_btn_x"):
            sys.exit(f"Rapid Shot must stay on X id 2: {name}")
    hellfire_mra = ET.fromstring(
        files[f"Assets/{PLATFORM}/{CORE}/Hellfire (2P).mra"])
    hellfire_region = hellfire_mra.find(
        "./switches/dip[@name='Region']")
    if hellfire_region is None or \
            hellfire_region.get("bits") != "16,17" or \
            hellfire_region.get("ids") != "Japan,USA,Europe,Europe":
        sys.exit("Hellfire MRA Region must use TJUMP bits 16,17")
    hellfire1_mra = ET.fromstring(
        files[f"Assets/{PLATFORM}/{CORE}/_alternatives/"
              "Hellfire (1P, Checkpoints).mra"])
    hellfire1_region = hellfire1_mra.find(
        "./switches/dip[@name='Region']")
    if hellfire1_region is None or \
            hellfire1_region.get("bits") != "16,17" or \
            hellfire1_region.get("ids") != "Japan,USA,Europe,Europe":
        sys.exit("Hellfire (1P, Checkpoints) MRA Region must use TJUMP "
                 "bits 16,17")
    # Alternatives added 2026-12-26: instance, MRA and both
    # mirrored presets must all be present (Syl's approval:
    # Out Zone Harder + Hellfire 1P, curated set only).
    for alt_name in ("Out Zone (Harder)", "Hellfire (1P, Checkpoints)"):
        for path in (
                f"Assets/{PLATFORM}/{CORE}/_alternatives/"
                f"{alt_name}.json",
                f"Assets/{PLATFORM}/{CORE}/_alternatives/"
                f"{alt_name}.mra",
                f"Presets/{CORE}/Input/{PLATFORM}/{CORE}/"
                f"_alternatives/{alt_name}.json",
                f"Presets/{CORE}/Interact/{PLATFORM}/{CORE}/"
                f"_alternatives/{alt_name}.json"):
            if path not in files:
                sys.exit(f"alternative file missing: {path}")
    # Dash menu names (Syl, 2026-12-26): U+2215 DIVISION
    # SLASH does not render in the PocketOS font, so the
    # instance, MRA and both preset filenames use " - ";
    # the slash forms must not come back.
    for dash_name in ("Truxton - Tatsujin",
                      "Rally Bike - Dash Yarou"):
        for path in (f"Assets/{PLATFORM}/{CORE}/{dash_name}.json",
                     f"Assets/{PLATFORM}/{CORE}/{dash_name}.mra",
                     f"Presets/{CORE}/Input/{PLATFORM}/{CORE}/"
                     f"{dash_name}.json",
                     f"Presets/{CORE}/Interact/{PLATFORM}/{CORE}/"
                     f"{dash_name}.json"):
            if path not in files:
                sys.exit(f"dash-named file missing: {path}")
    for name in files:
        if "∕" in name:
            sys.exit(f"division slash in package filename: {name}")
    preset_sizes = []
    for name, blob in files.items():
        if "/Interact/" in name:
            if len(blob) > 6000:
                sys.exit(f"interact preset too large: {name} "
                         f"{len(blob)} bytes")
            preset_sizes.append(len(blob))

    with zipfile.ZipFile(args.out, "w", zipfile.ZIP_DEFLATED) as z:
        for name in sorted(files):
            z.writestr(name, files[name])
    print(f"{args.out}: {len(files)} files, zero ROMs, "
          f"interact presets {preset_sizes} bytes, "
          f"bitstream {len(rbf)} bytes")


if __name__ == "__main__":
    main()
