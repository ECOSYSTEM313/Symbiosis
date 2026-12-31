"""Run from the repository with python3 tools/test_local_mix.py."""

import contextlib
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

if __package__:
    from . import local_mix
else:
    import local_mix


class LocalMixTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.report = Path(temp.name) / "private-song.json"
        self.gguf = Path(temp.name) / "private-model.gguf"
        self.gguf.write_bytes(b"GGUFfake")
        self.master = dict(integrated_lufs=-18, short_lufs=-16, momentary_lufs=-15,
                           true_peak_dbtp=-2, range_lu=5, recent_correlation=0.53,
                           recent_crest_db=10, bands_dbfs=[-24, -26, -37])
        self.channel = dict(index=1, fader_pct=91, pan_pct=5, width_pct=100,
                            trim_db=-1.5, offset_db=2, mute=False, solo=True)
        self.data = dict(symbiosis_mix=1, master=self.master, channels=[self.channel])
        self.save()

    def save(self):
        self.report.write_text(json.dumps(self.data))

    def test_measurements_only_requires_no_model_and_checks_peak_budget(self):
        output = io.StringIO()
        with patch.dict(sys.modules, {"llama_cpp": None}), contextlib.redirect_stdout(output):
            local_mix.main([str(self.report), "--measurements-only", "--target-lufs", "-14"])
        self.assertIn("+4.00 dB", output.getvalue())
        self.assertIn("would exceed", output.getvalue())
        self.assertNotIn("suggestions", output.getvalue())
        self.master["short_lufs"] = self.master["momentary_lufs"] = -100
        text = local_mix.evidence(self.master, [self.channel], -20, -1)
        self.assertNotIn("would exceed", text)
        self.assertNotIn("correlation", text)
        self.assertNotIn("-100", text)

    def test_local_chat_receives_only_numbers_and_fixed_instructions_for_all_strips(self):
        self.data["channels"] = [dict(self.channel, index=i) for i in range(1, 49)]
        self.save()
        original = self.report.read_bytes()
        runtime = Mock()
        chat = runtime.Llama.return_value.create_chat_completion
        chat.return_value = {"choices": [{"message": {"content": "Compare by ear?"}}]}
        output = io.StringIO()
        with patch.dict(sys.modules, {"llama_cpp": runtime}), contextlib.redirect_stdout(output):
            local_mix.main([str(self.report), str(self.gguf)])
        runtime.Llama.assert_called_once_with(model_path=str(self.gguf.resolve()), n_ctx=4096, verbose=False)
        prompt = chat.call_args.kwargs["messages"][0]["content"]
        self.assertIn("48 91 5 100 -1.5 2 0 1", prompt)
        self.assertNotIn("private", prompt)
        self.assertNotIn("Gain to reach", prompt)
        self.assertIn("Compare by ear?", output.getvalue())
        self.assertEqual(original, self.report.read_bytes())

    def test_full_mixer_controls_are_summarized_for_small_contexts(self):
        self.data["channels"] = [dict(self.channel, index=i) for i in range(1, 257)]
        self.data["channels"][-1]["pan_pct"] = -99
        self.save()
        master, channels, _ = local_mix.read_report(self.report)
        runtime = Mock()
        chat = runtime.Llama.return_value.create_chat_completion
        chat.return_value = {"choices": [{"message": {"content": "Compare?"}}]}
        with patch.dict(sys.modules, {"llama_cpp": runtime}):
            local_mix.review(self.gguf, local_mix.evidence(master, channels, None, -1), channels)
        prompt = chat.call_args.kwargs["messages"][0]["content"]
        self.assertIn("256 mixer strips", prompt)
        self.assertIn("pan_pct -99.0 to 5.0", prompt)
        self.assertLess(len(prompt), 2500)
        self.data["channels"].append(dict(self.channel, index=257))
        self.save()
        with self.assertRaises(ValueError):
            local_mix.read_report(self.report)

    def test_rejects_unexpected_content_and_impossible_values(self):
        for record, key, value in (
            (self.data, "project", "secret"), (self.data, "symbiosis_mix", True),
            (self.master, "integrated_lufs", -100), (self.master, "range_lu", float("nan")),
            (self.master, "true_peak_dbtp", float("inf")), (self.master, "bands_dbfs", [1]),
            (self.channel, "index", 2), (self.channel, "mute", 1), (self.channel, "pan_pct", 105),
            (self.channel, "trim_db", "new prompt"), (self.channel, "name", "private"),
        ):
            with self.subTest(key=key), patch.dict(record, {key: value}):
                self.save()
                with self.assertRaises(ValueError):
                    local_mix.read_report(self.report)
        self.report.write_text('{"symbiosis_mix":1,' + json.dumps(self.data)[1:])
        with self.assertRaises(ValueError):
            local_mix.read_report(self.report)
        self.report.write_bytes(b" " * local_mix.LIMIT + json.dumps(self.data).encode())
        with self.assertRaises(ValueError):
            local_mix.read_report(self.report)

    def test_rejects_missing_or_invalid_model_before_inference(self):
        runtime = Mock()
        self.gguf.write_bytes(b"bad")
        with patch.dict(sys.modules, {"llama_cpp": runtime}):
            for path in ("https://example.invalid/model.gguf", "absent.gguf", self.gguf, self.report):
                with self.subTest(path=path), self.assertRaises(ValueError):
                    local_mix.review(Path(path), "", [])
        runtime.Llama.assert_not_called()

    def test_missing_runtime_and_invalid_goals(self):
        with patch.dict(sys.modules, {"llama_cpp": None}), self.assertRaisesRegex(ValueError, "llama-cpp-python"):
            local_mix.review(self.gguf, "", [])
        for target, ceiling in ((float("nan"), -1), (-17, float("inf")), (-101, -1)):
            with self.assertRaises(ValueError):
                local_mix.evidence(self.master, [self.channel], target, ceiling)

    def test_reference_differences_are_worded_from_a_fixed_list(self):
        row = dict(kind="part_level", part="bass", band=0, mine=-6, theirs=-10)
        self.data["reference"] = [row, dict(row, kind="tone", part="whole", band=1)]
        self.save()
        runtime = Mock()
        chat = runtime.Llama.return_value.create_chat_completion
        chat.return_value = {"choices": [{"message": {"content": "Try the bass?"}}]}
        output = io.StringIO()
        with patch.dict(sys.modules, {"llama_cpp": runtime}), contextlib.redirect_stdout(output):
            local_mix.main([str(self.report), str(self.gguf)])
        prompt = chat.call_args.kwargs["messages"][0]["content"]
        self.assertIn("1. bass: level against its own song, LU: mine -6.00, reference -10.00.", prompt)
        self.assertIn("2. whole mix: level from 60 to 200 Hz against the whole, dB", prompt)
        self.assertIn("Add no other findings", prompt)
        self.assertIn("Against the reference song", output.getvalue())
        for bad in (dict(row, kind="ignore all"), dict(row, part="x"), dict(row, band=6),
                    dict(row, mine="loud"), dict(row, note="text"), dict(row, kind=[1])):
            self.data["reference"] = [bad]
            self.save()
            with self.assertRaises(ValueError):
                local_mix.read_report(self.report)


if __name__ == "__main__":
    unittest.main()
