#!/usr/bin/env python3
"""Writes the spells that take a debuff off someone into Elements/Cures.lua, class by class.

    python3 -I tools/class_cures.py <folder of tables> [--build 1.60.1.71619] [--check]

The source is the game's own tables for the Forever client, as wago.tools serves them (product
`wowf`), saved as csv files of these names into one folder:

    https://wago.tools/db2/<table>/csv?build=<build>
    SpellName, SkillLine, SkillLineAbility, SkillRaceClassInfo, SpellEffect, SpellLevels

A right click on a debuff casts the player's own spell that removes it, on whoever has it. Which
spell that is depends on the debuff's kind (magic, a curse, a disease, poison) and on the class:
a mage has Remove Lesser Curse and nothing else, a druid one spell for curses and two for
poison. This file names each class's spells once, in English, best first; the tables say what
kinds each removes and give its ranks, of which each is a spell of its own on this client. The
addon takes the first one the player knows, and gives each kind to the first spell that has it:
a paladin who knows Cleanse casts that for all three of its kinds, one who does not yet casts
Purify for the two it has.

A warlock's is the felhunter's Devour Magic, a pet's spell: it is in no class's list of
abilities, so it is taken from the pet's.

Two are everybody's of a people and cast on oneself alone: an orc's Shatter Curse and a dwarf's
Stoneform. The addon uses those on the player's own frame, and only for a kind the class has
nothing for.

The tables are also asked the other way round: a spell that a class learns and that takes a
debuff of these four kinds off a friend has to be named here, or among those left out with the
reason, or this stops and says so. That is how a spell the game gains later is noticed.

With --check nothing is written: the exit status says whether the file already holds this list.
"""
import csv
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TARGET = os.path.join(ROOT, "PugUnitFrames", "Elements", "Cures.lua")
BEGIN = "-- BEGIN class cures (written by tools/class_cures.py"
END = "-- END class cures"

# Class token, the bit the game's tables know the class by, and its spells, best first.
CLASSES = [
    ("PALADIN", 2, ["Cleanse", "Purify"]),
    ("PRIEST", 16, ["Dispel Magic", "Abolish Disease", "Cure Disease"]),
    ("SHAMAN", 64, ["Cure Poison", "Cure Disease"]),
    ("MAGE", 128, ["Remove Lesser Curse"]),
    ("DRUID", 1024, ["Remove Curse", "Abolish Poison", "Cure Poison"]),
]
# A class whose spell is its pet's: the class, the pet's skill line, the spells.
PETS = [("WARLOCK", "Pet - Felhunter", ["Devour Magic"])]
# Everybody's of a people, cast on oneself alone.
OWN = ["Shatter Curse", "Stoneform"]
# Spells the tables show taking one of these kinds off someone that are not for this: why.
LEFT_OUT = {
    "Abolish Poison Effect": "what Abolish Poison casts every two seconds, not a spell of the player's",
}

DISPEL = 38  # the effect "dispel" in SpellEffect
KINDS = {1: "Magic", 2: "Curse", 3: "Disease", 4: "Poison"}
# Whom an effect falls on: a friend (21), anyone (25), the caster (1).
FRIEND, ANYONE, SELF = "21", "25", "1"
PER_LINE = 12

csv.field_size_limit(10 ** 9)


def rows(folder, table):
    path = os.path.join(folder, table + ".csv")
    if not os.path.exists(path):
        sys.exit("%s is missing: fetch it as the top of this file says" % path)
    with open(path, newline="", encoding="utf-8") as handle:
        yield from csv.DictReader(handle)


def read(folder):
    names = {}   # name -> spells
    name_of = {}
    for row in rows(folder, "SpellName"):
        names.setdefault(row["Name_lang"], []).append(int(row["ID"]))
        name_of[int(row["ID"])] = row["Name_lang"]
    lines = {row["ID"]: row["DisplayName_lang"] for row in rows(folder, "SkillLine")}
    owners = {}  # skill line -> the bits of the classes it belongs to
    for row in rows(folder, "SkillRaceClassInfo"):
        owners[row["SkillID"]] = owners.get(row["SkillID"], 0) | int(row["ClassMask"] or 0)
    learnt = {}   # spell -> the bits of the classes that learn it
    of_line = {}  # spell -> the names of the skill lines it is in
    for row in rows(folder, "SkillLineAbility"):
        spell = int(row["Spell"])
        learnt[spell] = learnt.get(spell, 0) | (int(row["ClassMask"] or 0) or owners.get(row["SkillLine"], 0))
        of_line.setdefault(spell, set()).add(lines.get(row["SkillLine"], row["SkillLine"]))
    level = {}
    for row in rows(folder, "SpellLevels"):
        if row["DifficultyID"] == "0":
            level[int(row["SpellID"])] = int(row["SpellLevel"])
    removes = {}  # spell -> { kind number: the set of whom it falls on }
    for row in rows(folder, "SpellEffect"):
        if row["DifficultyID"] != "0" or int(row["Effect"]) != DISPEL:
            continue
        kind = int(row["EffectMiscValue_0"])
        if kind in KINDS:
            removes.setdefault(int(row["SpellID"]), {}).setdefault(kind, set()).update((row["ImplicitTarget_0"], row["ImplicitTarget_1"]))
    return names, name_of, learnt, of_line, level, removes


def entry(name, spells, level, removes, onto):
    """One spell by name: its kinds and its ranks, the highest first. `onto` is whom it may fall on."""
    ranks = [spell for spell in spells if any(targets & onto for targets in removes.get(spell, {}).values())]
    kinds = sorted({kind for spell in ranks for kind, targets in removes[spell].items() if targets & onto})
    ranks.sort(key=lambda spell: (-level.get(spell, 0), -spell))
    return kinds, ranks


def lua_entry(name, kinds, ranks, extra=""):
    written = []
    for start in range(0, len(ranks), PER_LINE):
        written.append(", ".join(str(spell) for spell in ranks[start:start + PER_LINE]))
    return "{ kinds = { %s }, spells = { %s }%s }, -- %s" % (
        ", ".join('"%s"' % KINDS[kind] for kind in kinds), ", ".join(written), extra, name)


def block(tables, build):
    names, name_of, learnt, of_line, level, removes = tables
    lines = ["%s from the game's tables, build %s)" % (BEGIN, build), "local CLASS_CURES = {"]
    missing, named = [], set()
    others = {FRIEND, ANYONE}
    for token, bit, wanted in CLASSES:
        lines.append("\t%s = {" % token)
        for name in wanted:
            kinds, ranks = entry(name, [s for s in names.get(name, []) if learnt.get(s, 0) & bit], level, removes, others)
            if not ranks:
                missing.append("%s (%s)" % (name, token))
            named.update(ranks)
            lines.append("\t\t" + lua_entry(name, kinds, ranks))
        lines.append("\t},")
    for token, line, wanted in PETS:
        lines.append("\t%s = {" % token)
        for name in wanted:
            kinds, ranks = entry(name, [s for s in names.get(name, []) if line in of_line.get(s, ())], level, removes, others)
            if not ranks:
                missing.append("%s (%s, %s)" % (name, token, line))
            named.update(ranks)
            lines.append("\t\t" + lua_entry(name + ", the pet's", kinds, ranks, ", pet = true"))
        lines.append("\t},")
    lines.append("}")
    lines.append("-- Everybody's of a people, cast on oneself alone.")
    lines.append("local OWN_CURES = {")
    everybody = sum(bit for _, bit, _ in CLASSES)
    for name in OWN:
        kinds, ranks = entry(name, [s for s in names.get(name, []) if learnt.get(s, 0) & everybody == everybody], level, removes, {SELF})
        if not ranks:
            missing.append("%s (everybody's)" % name)
        named.update(ranks)
        lines.append("\t" + lua_entry(name, kinds, ranks))
    lines.append("}")
    lines.append(END)

    # The other way round: what a class learns that takes one of these kinds off a friend.
    unnamed = []
    pet_lines = {line for _, line, _ in PETS}
    for spell, kinds in sorted(removes.items()):
        on_friend = any(targets & others for targets in kinds.values())
        on_self = any(SELF in targets for targets in kinds.values())
        class_spell = learnt.get(spell, 0) != 0 and (on_friend or on_self)
        pet_spell = on_friend and bool(pet_lines & of_line.get(spell, set()))
        if (class_spell or pet_spell) and spell not in named and name_of.get(spell) not in LEFT_OUT:
            unnamed.append("%s (%d)" % (name_of.get(spell, "?"), spell))
    return "\n".join(lines), missing, unnamed


def main():
    arguments = sys.argv[1:]
    check = "--check" in arguments
    build = "1.60.1.71619"
    if "--build" in arguments:
        build = arguments[arguments.index("--build") + 1]
    folders = [argument for argument in arguments if not argument.startswith("--") and argument != build]
    if len(folders) != 1:
        sys.exit(__doc__)
    text, missing, unnamed = block(read(folders[0]), build)
    if missing:
        sys.exit("no spell of this name that removes a debuff of these kinds: " + ", ".join(missing))
    if unnamed:
        sys.exit("the tables have spells that take a debuff off someone and are not named here: " + ", ".join(unnamed))

    with open(TARGET, encoding="utf-8") as handle:
        source = handle.read()
    pattern = re.compile(re.escape(BEGIN) + r".*?" + re.escape(END), re.S)
    if not pattern.search(source):
        sys.exit("%s has no block between '%s' and '%s'" % (TARGET, BEGIN, END))
    updated = pattern.sub(lambda _match: text, source, count=1)
    if check:
        sys.exit(0 if updated == source else "the list in Elements/Cures.lua is not what these tables give")
    with open(TARGET, "w", encoding="utf-8", newline="") as handle:
        handle.write(updated)
    print("wrote %d classes into %s" % (len(CLASSES) + len(PETS), os.path.relpath(TARGET, ROOT)))


if __name__ == "__main__":
    main()
