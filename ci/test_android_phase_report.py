import unittest

from measure_android_frames import phase_report


class PhaseReportTest(unittest.TestCase):
    def test_transitions_ring_gaps_and_frame_budget(self):
        ms = 1_000_000
        frames = [t * ms for t in (0, 16, 33, 60, 85, 100, 117, 137, 160)]
        samples = [(0, 0, 33 * ms), (1, 33 * ms, 85 * ms), (2, 100 * ms, 160 * ms)]

        def event(t, match, phase, endgame="idle", fireball=False):
            return dict(at_ns=str(t * ms), match=match, phase=phase, endgame=endgame, fireball=fireball)

        windows = [dict(phase_changes=[event(0, 1, "playing"), event(33, 1, "playing", fireball=True)]),
                   dict(phase_changes=[event(40, 1, "playing", "heroes"), event(85, 2, "restart"),
                                       event(117, 2, "intro")])]
        result = phase_report(frames, samples, windows, [], 60)
        self.assertEqual(result["uncovered_intervals"], 1)
        g = result["groups"]
        self.assertEqual(g["playing"]["over_budget"], 1)
        self.assertEqual(g["phase_transition"]["intervals"], 1)
        self.assertNotIn("playing/fireball", g)  # No whole interval during this short effect.
        self.assertEqual(g["playing/heroes"]["seconds"], 0.025)
        self.assertEqual(g["restart"]["seconds"], 0.017)
        self.assertEqual(g["intro"]["intervals"], 2)
        self.assertEqual(sum(s["intervals"] for s in g.values()), len(frames) - 2)

    def test_legacy_windows_do_not_imply_a_phase(self):
        second = 1_000_000_000
        frames = [0, second, 2 * second, 15 * second, 17 * second]
        windows = [dict(phase="playing")]
        lines = ['PHONEAUDIT TERMINAL {"at_ns":"1000000000"}']
        result = phase_report(frames, [(0, 0, 17 * second)], windows, lines, 60)
        self.assertEqual(result["source"], "terminal_markers_only")
        self.assertEqual(result["groups"]["within_14s_of_terminal"]["intervals"], 2)
        self.assertEqual(result["groups"]["unlabelled"]["intervals"], 2)
        self.assertNotIn("playing", result["groups"])
        self.assertEqual(result["result_state_entries"], [])

    def test_result_marker_adjacent_presentations_and_capture_gaps(self):
        ms = 1_000_000
        frames = [t * ms for t in (0, 16, 49, 65, 90, 106, 123, 140)]
        samples = [(0, 0, 65 * ms), (1, 90 * ms, 140 * ms)]
        def event(t, match, state, fireball=False):
            return dict(at_ns=str(t * ms), match=match, phase="playing", endgame=state, fireball=fireball)
        windows = [dict(phase_changes=[event(0, 1, "heroes"), event(27, 1, "result")]),
                   dict(phase_changes=[event(55, 1, "result", True), event(65, 2, "heroes"),
                                       event(78, 2, "result"), event(93, 3, "heroes"), event(106, 3, "result")])]
        report = phase_report(frames, samples, windows, [], 60)
        entries = [(r["match"], r["interval_ending_at_first_present_ms"], r["interval_after_first_present_ms"])
                   for r in report["result_state_entries"]]
        self.assertEqual(entries, [(1, 33, 16), (2, None, None), (3, 16, 17)])


if __name__ == "__main__":
    unittest.main()
