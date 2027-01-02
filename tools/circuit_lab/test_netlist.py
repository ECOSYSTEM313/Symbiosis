"""The netlist importer must parse data only, including untrusted input."""

import json
from pathlib import Path
import tempfile
import unittest

import netlist


STACK = """* Passive, centered controls
Rsource IN N3 38kOhm
Rslope n3 6 100K
Ctreble 3 N4 250pF ; 0.25 nF
Cbass N6 5 .1u
Cmid 6 7 47e-9
Rtop 4 OUT 125k
Rbottom 2 5 125k
Rbass 5 7 62.5k
Rmid 7 GND 5000
Rload out 0 1Meg
.end
"""
PULSE = "C1 in Out 100n\nR1 out GND 68k\n"


class NetlistTests(unittest.TestCase):
    def test_stack_stock_and_pins(self):
        board = netlist.parse(STACK)
        self.assertEqual((board["version"], board["count"], len(board["items"])), (1, 10, 16))
        items = board["items"]
        self.assertEqual([i["amount"] for i in items[:10]],
                         [38000, 100000, 0.25, 100, 47, 125000, 125000, 62500, 5000, 1000000])
        self.assertEqual([(i["a"], i["b"]) for i in items[:10]],
                         [(1, 3), (3, 6), (3, 4), (6, 5), (6, 7), (4, 2),
                          (2, 5), (5, 7), (7, 0), (2, 0)])
        self.assertEqual(items[2]["own"]["ref"], "Ctreble")
        self.assertEqual(items[2]["own"]["kind"], "capacitor")
        self.assertEqual(items[0]["own"]["kind"], "resistor")
        for part in items[:10]:
            self.assertEqual(part["amount"], part["own"]["amount"])
            self.assertEqual(part["own"]["origin"], "nominal")
            self.assertNotIn("measured", part["own"])
        self.assertEqual(items[10:], [{}] * 6)

    def test_exact_bounds_and_unit_conversions(self):
        for text, expected in {"1m": 0.001, "1M": 0.001, "1.5R": 1.5, "5.2Ω": 5.2,
                               "2E3": 2000, "10MEG": 1e7}.items():
            self.assertEqual(netlist.amount(text, "R"), expected)
        for text, expected in {"1p": 0.001, "2.2nF": 2.2, "100n": 100, ".22u": 220,
                               "4.7µF": 4700, "4.7μF": 4700, "10mF": 1e7}.items():
            self.assertEqual(netlist.amount(text, "C"), expected)
        for kind, token in (("C", "0.99999999999999999999p"), ("R", "10000000.00000000001"),
                            ("R", "0.0001"), ("C", "10.1mF"), ("C", "10Ohm"), ("R", "1uF"),
                            ("R", "1e999999999999"), ("C", "1nTyp")):
            with self.subTest(value=token), self.assertRaises(ValueError):
                netlist.amount(token, kind)

    def test_comments_are_never_part_of_board(self):
        source = " * private\r\n; private\r\nC1 IN out 100n // private\nR1 2 0 68k $ private\n"
        self.assertEqual(netlist.parse(source), netlist.parse(PULSE))
        self.assertNotIn("private", json.dumps(netlist.parse(source)))

    def test_invalid_electrical_connections(self):
        for source in ("", "R1 1 2 1", "C1 1 0 1n\nR1 2 0 1k", "R1 IN 0 1k",
                       PULSE + "R2 5 6 1k", PULSE + "R2 1 IN 1", PULSE + "C2 GND 0 1n",
                       PULSE + "R2 IN N10 1k", PULSE + "R2 IN supply 10"):
            with self.subTest(source=source), self.assertRaises(ValueError):
                netlist.parse(source)

    def test_unsupported_syntax_cannot_run_or_change_the_deck(self):
        for extra in (".control", ".include anything", ".param x=2", ".end\nR7 1 2 10",
                      ".end\n.end", "V1 IN 0 1", "D1 OUT 0 test", "L1 2 0 10n", "X1 1 2 net",
                      "R2 1 2 {value}", "R2 1 2 1+2", "+ 1 2 10", "R2 1 2 1 TC=1",
                      "R2 IN OUT 10k\x00", "r1 1 2 10", "R1234567890 1 2 1",
                      "R2 1 2 nan", "R2 1 2 inf", "R2 1 2 -1", "R2 1 2 0"):
            with self.subTest(extra=extra), self.assertRaisesRegex(ValueError, "line|control"):
                netlist.parse(PULSE + extra)

    def test_layout_for_every_supported_count(self):
        source = PULSE
        for n in range(2, 17):
            items = netlist.parse(source)["items"][:n]
            points = {(p["x"], p["y"]) for p in items}
            self.assertEqual(len(points), n)
            for x, y in points:
                self.assertTrue(0 <= x <= 1000 and 0 <= y <= 1000)
            source += f"R{n} N9 0 100\n"
        with self.assertRaisesRegex(ValueError, "at most 16"):
            netlist.parse(source)

    def test_local_slot_exclusive_creation_and_size_limit(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            src = folder / "input.cir"
            src.write_text(PULSE, encoding="utf-8-sig")
            path = netlist.convert(src, folder, 8)
            self.assertEqual(path.name, "Bench-8.circuit.json")
            self.assertEqual(json.loads(path.read_text()), netlist.parse(PULSE))
            src.write_text(STACK)
            with self.assertRaises(FileExistsError):
                netlist.convert(src, folder, 8)
            self.assertEqual(json.loads(path.read_text()), netlist.parse(PULSE))
            for slot in (0, 9):
                with self.assertRaises(ValueError):
                    netlist.convert(src, folder, slot)
            src.write_text(PULSE + "*" * 65536)
            with self.assertRaises(ValueError):
                netlist.convert(src, folder, 1)
            self.assertFalse((folder / "Bench-1.circuit.json").exists())


if __name__ == "__main__":
    unittest.main()
