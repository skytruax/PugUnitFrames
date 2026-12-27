#!/usr/bin/env python3
"""Writes the spells the target's and the focus's range is measured by into Elements/Range.lua.

    python3 -I tools/class_reach.py <folder of tables> [--build 1.60.1.71619] [--check]

The source is the game's own tables for the Forever client, as wago.tools serves them (product
`wowf`), saved as csv files of these names into one folder:

    https://wago.tools/db2/<table>/csv?build=<build>
    SpellName, SkillLineAbility, SkillRaceClassInfo, SpellMisc, SpellRange

A target or a focus fades while it is out of reach of every spell listed here for the player's
class: the attacks for someone who can be attacked, the helping spells for someone who can be
helped. So a list holds the spells a class reaches furthest with, and one from the first level
on, and for a class that fights hand to hand one of those too, so that a target is not called
out of reach for standing too near a bow. A spell is named once, in English, and every rank of
it goes into the list: each rank is a spell of its own on this client, and the addon asks about
the first one the player knows.

Left out on purpose: marks and tricks that reach further than anything that hurts or heals
(Hunter's Mark at a hundred yards, Mind Soothe, Soothe Animal, Beast Lore). With those in the
list a target would stay in full where nothing of use can be cast on it.

Left out since 0.3.21: a hunter's Summon Hawk. It was in the list of 0.3.20 because it has no
least distance and so closes the three yards between the blade's reach and the bow's. A hunter
then found the target in full as far as Hunter's Mark reaches, a hundred yards. The tables give
the talent 35 yards, and the two spells that put the hawks into the world the very hundred of
Hunter's Mark ("Vision Range"); which of the two the game answers by cannot be seen from here.
So a hunter is measured by the shots that player asked for, and by the blade.

Of the spells of a name only those are taken that the class learns (the game's list of
abilities by skill line) and that have a reach of their own: the tables hold the same names for
creatures' spells and for effects that are cast on the caster.

With --check nothing is written: the exit status says whether the file already holds this list.
"""
import csv
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TARGET = os.path.join(ROOT, "PugUnitFrames", "Elements", "Range.lua")
BEGIN = "-- BEGIN class reach (written by tools/class_reach.py"
END = "-- END class reach"

# Class token, the bit the game's tables know the class by, the attacks, the helping spells.
CLASSES = [
    ("WARRIOR", 1, ["Charge", "Intercept", "Throw", "Shoot Bow", "Shoot Gun", "Shoot Crossbow", "Heroic Strike"], []),
    ("PALADIN", 2, ["Exorcism", "Hammer of Wrath", "Holy Shock", "Judgement", "Hammer of Justice"],
     ["Holy Light", "Flash of Light", "Holy Shock"]),
    ("HUNTER", 4, ["Auto Shot", "Arcane Shot", "Aimed Shot", "Raptor Strike"], []),
    ("ROGUE", 8, ["Throw", "Shoot Bow", "Shoot Gun", "Shoot Crossbow", "Shuriken Toss", "Sinister Strike"], []),
    ("PRIEST", 16, ["Mind Spike", "Smite", "Shadow Word: Pain", "Mind Blast"],
     ["Lesser Heal", "Heal", "Flash Heal", "Greater Heal", "Renew"]),
    ("SHAMAN", 64, ["Lightning Bolt", "Earth Shock"], ["Healing Wave", "Lesser Healing Wave", "Chain Heal"]),
    ("MAGE", 128, ["Fireball", "Frostbolt", "Arcane Missiles"], ["Regeneration", "Arcane Intellect"]),
    ("WARLOCK", 256, ["Shadow Bolt", "Immolate", "Corruption"], []),
    ("DRUID", 1024, ["Wrath", "Moonfire"], ["Healing Touch", "Rejuvenation", "Regrowth"]),
]

# A reach in yards that is one: nought is a spell cast on the caster, a hundred is "as far as can
# be seen" and stands on effects, not on anything a player casts at someone.
NEAREST, FURTHEST = 1, 60
PER_LINE = 12

csv.field_size_limit(10 ** 9)


def rows(folder, table):
    path = os.path.join(folder, table + ".csv")
    if not os.path.exists(path):
        sys.exit("%s is missing: fetch it as the top of this file says" % path)
    with open(path, newline="", encoding="utf-8") as handle:
        yield from csv.DictReader(handle)


def read(folder):
    names = {}
    for row in rows(folder, "SpellName"):
        names.setdefault(row["Name_lang"], []).append(int(row["ID"]))
    # A skill line that belongs to one class alone (Fire, Restoration): its abilities are that
    # class's also where the ability's own row names no class.
    owners = {}
    for row in rows(folder, "SkillRaceClassInfo"):
        owners.setdefault(row["SkillID"], set()).add(int(row["ClassMask"] or 0))
    learnt = {}  # spell -> the bits of the classes that learn it
    for row in rows(folder, "SkillLineAbility"):
        mask = int(row["ClassMask"] or 0)
        if mask == 0:
            masks = owners.get(row["SkillLine"], set())
            mask = next(iter(masks)) if len(masks) == 1 else 0
        learnt[int(row["Spell"])] = learnt.get(int(row["Spell"]), 0) | mask
    reaches = {}
    for row in rows(folder, "SpellRange"):
        reaches[row["ID"]] = max(float(row["RangeMax_0"]), float(row["RangeMax_1"]))
    reach = {}  # spell -> yards
    for row in rows(folder, "SpellMisc"):
        if row["DifficultyID"] == "0":
            reach[int(row["SpellID"])] = reaches.get(row["RangeIndex"], 0)
    return names, learnt, reach


def spells_of(name, bit, names, learnt, reach):
    return sorted(spell for spell in names.get(name, [])
                  if learnt.get(spell, 0) & bit and NEAREST <= reach.get(spell, 0) <= FURTHEST)


def block(tables, build):
    names, learnt, reach = tables
    lines = ["%s from the game's tables, build %s)" % (BEGIN, build), "local CLASS_REACH = {"]
    missing = []
    for token, bit, attacks, helps in CLASSES:
        lines.append("\t%s = {" % token)
        for key, group in (("attack", attacks), ("help", helps)):
            lines.append("\t\t%s = {" % key)
            for name in group:
                spells = spells_of(name, bit, names, learnt, reach)
                if not spells:
                    missing.append("%s (%s)" % (name, token))
                yards = sorted({reach[spell] for spell in spells})
                lines.append("\t\t\t{ -- %s, %s yards" % (name, " or ".join("%g" % y for y in yards)))
                for start in range(0, len(spells), PER_LINE):
                    lines.append("\t\t\t\t%s," % ", ".join(str(spell) for spell in spells[start:start + PER_LINE]))
                lines.append("\t\t\t},")
            lines.append("\t\t},")
        lines.append("\t},")
    lines.append("}")
    lines.append(END)
    return "\n".join(lines), missing


def main():
    arguments = sys.argv[1:]
    check = "--check" in arguments
    build = "1.60.1.71619"
    if "--build" in arguments:
        build = arguments[arguments.index("--build") + 1]
    folders = [argument for argument in arguments if not argument.startswith("--") and argument != build]
    if len(folders) != 1:
        sys.exit(__doc__)
    text, missing = block(read(folders[0]), build)
    if missing:
        sys.exit("no spell of this name that the class learns and that has a reach: " + ", ".join(missing))

    with open(TARGET, encoding="utf-8") as handle:
        source = handle.read()
    pattern = re.compile(re.escape(BEGIN) + r".*?" + re.escape(END), re.S)
    if not pattern.search(source):
        sys.exit("%s has no block between '%s' and '%s'" % (TARGET, BEGIN, END))
    updated = pattern.sub(lambda _match: text, source, count=1)
    if check:
        sys.exit(0 if updated == source else "the list in Elements/Range.lua is not what these tables give")
    with open(TARGET, "w", encoding="utf-8", newline="") as handle:
        handle.write(updated)
    print("wrote %d classes into %s" % (len(CLASSES), os.path.relpath(TARGET, ROOT)))


if __name__ == "__main__":
    main()
