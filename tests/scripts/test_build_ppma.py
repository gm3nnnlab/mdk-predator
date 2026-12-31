#!/usr/bin/env python3
"""Tests for the parts of scripts/build_ppma.py that need no ARM toolchain."""

import contextlib
import io
import os
import struct
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "scripts"))
import build_ppma  # noqa: E402

BASE = build_ppma.LINK_ADDRESS
RUN = build_ppma.RUN_ADDRESS
FIRMWARE = {"paint": [(0x1000, "T")], "font": [(0x2000, "R")]}


def words(*values):
    return struct.pack("<{}I".format(len(values)), *values)


class Registration(unittest.TestCase):
    def test_old_registration_is_removed(self):
        stock = "set(EXTCPPSRC\n\n\t#snake\n\texternal/snake/main.cpp\n)\nset(EXTAPPLIST\n\tsnake\n)\n"
        ours = stock.replace("set(EXTCPPSRC\n", "set(EXTCPPSRC\n\t#mdk_predator\n\texternal/mdk_predator/main.cpp\n")
        ours = ours.replace("set(EXTAPPLIST\n", "set(EXTAPPLIST\n\tmdk_predator\n")
        ours += "set_source_files_properties(external/mdk_predator/main.cpp PROPERTIES X y)\n"
        self.assertEqual(build_ppma.without_registration(ours), stock)
        self.assertEqual(build_ppma.without_registration(stock), stock)

    def test_line_endings_stay(self):
        self.assertEqual(build_ppma.without_registration("a\r\n\tmdk_predator\r\nb\r\n"), "a\r\nb\r\n")

    def test_old_copy_is_moved_not_deleted(self):
        with tempfile.TemporaryDirectory() as mayhem, contextlib.redirect_stdout(io.StringIO()):
            external = os.path.join(mayhem, "firmware", "application", "external")
            cmake = os.path.join(external, "external.cmake")
            for expected in ("mdk_predator.old", "mdk_predator.old2"):
                os.makedirs(os.path.join(external, "mdk_predator"))
                with open(cmake, "w") as f:
                    f.write("a\n\tmdk_predator\nb\n")
                build_ppma.restore_firmware_source(mayhem)
                with open(cmake) as f:
                    self.assertEqual(f.read(), "a\nb\n")
                self.assertEqual(os.listdir(external), ["external.cmake"])
                self.assertTrue(os.path.isdir(os.path.join(mayhem, expected)))


class Versions(unittest.TestCase):
    def test_version_strings_match_mayhem_releases(self):
        self.assertEqual(build_ppma.version_for_tags(["v3.0.0"]), "v3.0.0")
        self.assertEqual(build_ppma.version_for_tags(["nightly-tag-2026-12-31"]), "n_261231")
        self.assertEqual(build_ppma.version_for_tags(["nightly-tag-2026-12-23", "v3.0.0"]), "v3.0.0")
        self.assertIsNone(build_ppma.version_for_tags(["world_map"]))

    def test_latest_stable_is_numeric(self):
        listing = "".join("0\trefs/tags/{}\n".format(t) for t in
                          ["v2.9.0", "v2.10.1", "v2.10.1^{}", "nightly-tag-2026-12-31", "world_map"])
        self.assertEqual(build_ppma.latest_stable(listing), "v2.10.1")

    def test_no_release_is_an_error(self):
        with self.assertRaises(build_ppma.BuildError):
            build_ppma.latest_stable("0\trefs/tags/world_map\n")


class CompileCommand(unittest.TestCase):
    ENTRY = {
        "directory": "C:/m/build",
        "file": "C:/m/firmware/application/external/snake/main.cpp",
    }

    def check(self, command, windows):
        entry = dict(self.ENTRY, command=command)
        args, directory = build_ppma.app_compile_command([entry], "app.cpp", "app.obj", windows)
        self.assertEqual(directory, "C:/m/build")
        self.assertEqual(args[-4:], ["-c", "app.cpp", "-o", "app.obj"])
        self.assertIn('-DVERSION_STRING="v3.0.0"', args)
        self.assertFalse([a for a in args if "snake" in a])
        return args

    def test_posix(self):
        args = self.check("g++ '-DVERSION_STRING=\"v3.0.0\"' -Os -MD -MT snake.obj -MF snake.d "
                          "-o snake.obj -c " + self.ENTRY["file"], False)
        self.assertEqual(args[0], "g++")

    def test_windows(self):
        args = self.check('C:\\gcc\\g++.exe -DVERSION_STRING=\\"v3.0.0\\" -Os -o external\\snake.obj '
                          "-c C:\\m\\firmware\\application\\external\\snake\\main.cpp", True)
        self.assertEqual(args[0], "C:/gcc/g++.exe")


class Image(unittest.TestCase):
    def test_own_pointers_move_and_checksum_is_zero(self):
        raw = words(0, BASE + 9, 0x1001, 0x2000)
        image = build_ppma.make_image(raw, [
            (BASE + 4, "R_ARM_ABS32", BASE + 9, "own"),
            (BASE + 8, "R_ARM_ABS32", 0x1001, "paint"),
            (BASE + 12, "R_ARM_ABS32", 0x2000, "font"),
            (BASE + 2, "R_ARM_THM_CALL", BASE, "own"),
        ], FIRMWARE)
        values = struct.unpack("<5I", image)
        self.assertEqual(values[:4], (RUN, RUN + 9, 0x1001, 0x2000))
        self.assertEqual(sum(values) & 0xFFFFFFFF, 0)

    def test_code_that_looks_like_a_pointer_stays(self):
        image = build_ppma.make_image(words(0, BASE + 4), [], FIRMWARE)
        self.assertEqual(struct.unpack_from("<I", image, 4)[0], BASE + 4)

    def test_image_is_padded(self):
        self.assertEqual(len(build_ppma.make_image(words(0) + b"abc", [], FIRMWARE)), 12)

    def test_foreign_address_is_refused(self):
        with self.assertRaises(build_ppma.BuildError):
            build_ppma.make_image(words(0, 0x1015), [(BASE + 4, "R_ARM_ABS32", 0x1015, "paint")], FIRMWARE)
        with self.assertRaises(build_ppma.BuildError):
            build_ppma.make_image(words(0, 0), [(BASE + 4, "R_ARM_MOVW_ABS_NC", 0x1000, "paint")], FIRMWARE)

    def test_veneers(self):
        symbols = {"__paint_veneer": [(BASE, "t")]}
        self.assertEqual(build_ppma.check_veneers(words(0, 0, 0, 0x1001), symbols, FIRMWARE), 1)
        with self.assertRaises(build_ppma.BuildError):
            build_ppma.check_veneers(words(0, 0, 0, 0x1015), symbols, FIRMWARE)


class Relocations(unittest.TestCase):
    def test_only_the_wanted_section(self):
        text = """
Relocation section '.rel.text' at offset 0x1 contains 1 entry:
00000010  00000102 R_ARM_ABS32  00000001   other

Relocation section '.rel.external_app_mdk_predator' at offset 0x2 contains 1 entry:
 Offset     Info    Type                Sym. Value  Symbol's Name
adb00004  00000102 R_ARM_ABS32            00001001   paint
"""
        self.assertEqual(build_ppma.parse_relocations(text, build_ppma.SECTION),
                         [(BASE + 4, "R_ARM_ABS32", 0x1001, "paint")])


if __name__ == "__main__":
    unittest.main()
