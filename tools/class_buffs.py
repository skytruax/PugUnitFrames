#!/usr/bin/env python3
"""Writes the list of class buffs the player frame reminds of into Elements/Auras.lua.

    python3 -I tools/class_buffs.py SpellName.csv [--build 1.60.1.71139] [--check]

The source is the game's own table of spell names for the Forever client, as wago.tools serves
it (product `wowf`):

    https://wago.tools/db2/SpellName/csv?build=<build>

A buff is named here once, in English, and every spell of that name goes into the list: each
rank of a spell is a spell of its own on this client, and the table also holds the same name for
creatures' spells. Those extra numbers do no harm: a reminder is only shown for a group of which
the player knows a spell, and only the player's own buffs are looked at.

Which buffs: the ones a class keeps on itself all the time, and that run out or are lost on
death. Left out on purpose are buffs with charges that a fight uses up (Lightning Shield), short
ones that cost a fight's resources (Battle Shout), and ones only some builds or situations want
(resistance buffs). A reminder that blinks at someone who does not want the buff is worse than
none. Thorns was left out for that reason at first and is in since 0.3.10: the addon's author
plays a druid and missed it.

With --check nothing is written: the exit status says whether the file already holds this list.
"""
import csv
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TARGET = os.path.join(ROOT, "PugUnitFrames", "Elements", "Auras.lua")
BEGIN = "-- BEGIN class buffs (written by tools/class_buffs.py"
END = "-- END class buffs"

# Class token -> groups, each a list of spell names that do the same job. A group counts as
# there while any spell of it is on the player. The first name the player knows a spell of gives
# the reminder its icon, so the commonest comes first.
CLASSES = [
    ("MAGE", [
        ["Arcane Intellect", "Arcane Brilliance"],
        ["Ice Armor", "Frost Armor", "Mage Armor", "Molten Armor"],
    ]),
    ("PRIEST", [
        ["Power Word: Fortitude", "Prayer of Fortitude"],
        ["Inner Fire"],
        ["Divine Spirit", "Prayer of Spirit"],
    ]),
    ("DRUID", [
        ["Mark of the Wild", "Gift of the Wild"],
        ["Thorns"],
    ]),
    ("PALADIN", [
        ["Blessing of Might", "Blessing of Wisdom", "Blessing of Kings", "Blessing of Light",
         "Greater Blessing of Might", "Greater Blessing of Wisdom", "Greater Blessing of Kings"],
        ["Devotion Aura", "Retribution Aura", "Concentration Aura", "Sanctity Aura",
         "Fire Resistance Aura", "Frost Resistance Aura", "Shadow Resistance Aura"],
    ]),
    ("WARLOCK", [
        ["Demon Armor", "Demon Skin", "Fel Armor"],
    ]),
    ("HUNTER", [
        ["Aspect of the Hawk", "Aspect of the Monkey", "Aspect of the Cheetah", "Aspect of the Pack",
         "Aspect of the Wild", "Aspect of the Beast", "Aspect of the Viper", "Aspect of the Falcon"],
        ["Trueshot Aura"],
    ]),
]

PER_LINE = 12


def spells_by_name(path):
    names = {}
    with open(path, newline="", encoding="utf-8") as handle:
        for row in csv.DictReader(handle):
            names.setdefault(row["Name_lang"], []).append(int(row["ID"]))
    return names


def block(names, build):
    lines = ["%s from the game's spell names, build %s)" % (BEGIN, build), "local CLASS_BUFFS = {"]
    missing = []
    for token, groups in CLASSES:
        lines.append("\t%s = {" % token)
        for group in groups:
            ids = []
            for name in group:
                found = sorted(names.get(name, []))
                if not found:
                    missing.append(name)
                ids.extend(found)
            lines.append("\t\t{ -- %s" % ", ".join(group))
            for start in range(0, len(ids), PER_LINE):
                lines.append("\t\t\t%s," % ", ".join(str(number) for number in ids[start:start + PER_LINE]))
            lines.append("\t\t},")
        lines.append("\t},")
    lines.append("}")
    lines.append(END)
    return "\n".join(lines), missing


def main():
    arguments = sys.argv[1:]
    check = "--check" in arguments
    build = "1.60.1.71139"
    if "--build" in arguments:
        build = arguments[arguments.index("--build") + 1]
    paths = [argument for argument in arguments if not argument.startswith("--") and argument != build]
    if len(paths) != 1:
        sys.exit(__doc__)
    text, missing = block(spells_by_name(paths[0]), build)
    if missing:
        sys.exit("no spell of this name in the table: " + ", ".join(missing))

    with open(TARGET, encoding="utf-8") as handle:
        source = handle.read()
    pattern = re.compile(re.escape(BEGIN) + r".*?" + re.escape(END), re.S)
    if not pattern.search(source):
        sys.exit("%s has no block between '%s' and '%s'" % (TARGET, BEGIN, END))
    updated = pattern.sub(lambda _match: text, source, count=1)
    if check:
        sys.exit(0 if updated == source else "the list in Elements/Auras.lua is not what this table gives")
    with open(TARGET, "w", encoding="utf-8", newline="") as handle:
        handle.write(updated)
    print("wrote %d classes into %s" % (len(CLASSES), os.path.relpath(TARGET, ROOT)))


if __name__ == "__main__":
    main()
