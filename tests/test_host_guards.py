"""The host-side guards of zv_apply.py (2026-12-05), offline on the kit's simulated camera:
- the read-only check also reads the camera's system (NTSC / PAL) and stops a form of the other system before any write;
- when a step of an apply stops, the steps the session wrote before it are put back in the same session, newest first.
No camera is involved and no library, header or pin is changed."""
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "windows/tools/camera_tests/CT6_memory_read_check"))
import zv_apply  # noqa: E402   (adds the CT1 folder to the path)
import zv_run  # noqa: E402

RUNTIME = "OTHER (not counted: filled at run time)"


def s3_with(record=None, state=RUNTIME):
    row = {"name": "stored_record", "address": "0x25db0e4", "length": 368, "shown": None, "state": state}
    return {"coprocessor_sites": [row], "stored_record_hex": record.hex() if record is not None else None}


def changed(stock, where, count):
    """stock with `count` of the patched positions holding other bytes, and every byte outside them changed too (the run-time fill)."""
    hit = set(where[:count])
    return bytes(b ^ 0xff if i in hit or i not in where else b for i, b in enumerate(stock))


class CameraSystem(unittest.TestCase):
    def setUp(self):
        self.where, self.stock, self.new = zv_apply.record_signature()

    def test_the_signature_is_the_70_bytes_the_sensor_step_patches(self):
        self.assertEqual((len(self.where), len(self.stock), len(self.new)), (70, 368, 368))

    def test_stock_or_target_site_is_a_59_94_camera(self):
        for state in ("STOCK", "TARGET"):
            self.assertEqual(zv_apply.camera_system(s3_with(state=state)), "ntsc", state)

    def test_run_time_bytes_outside_the_70_do_not_count(self):
        self.assertEqual(zv_apply.camera_system(s3_with(changed(self.stock, self.where, 0))), "ntsc")
        self.assertEqual(zv_apply.camera_system(s3_with(changed(self.new, self.where, 0))), "ntsc")

    def test_a_pal_camera_differs_in_many_of_the_70(self):
        self.assertEqual(zv_apply.camera_system(s3_with(changed(self.stock, self.where, 44))), "pal")       # issue 14: 44 of the 70
        self.assertEqual(zv_apply.camera_system(s3_with(changed(self.stock, self.where, zv_apply.PAL_LIKE))), "pal")

    def test_a_few_differing_bytes_or_no_record_cannot_tell(self):
        self.assertIsNone(zv_apply.camera_system(s3_with(changed(self.stock, self.where, 3))))
        self.assertIsNone(zv_apply.camera_system(s3_with(None)))
        self.assertIsNone(zv_apply.camera_system(s3_with(self.stock[:100])))
        self.assertIsNone(zv_apply.camera_system({"coprocessor_sites": []}))

    def test_check_result_keeps_the_record_the_helper_prints(self):
        zv_run.use("check")
        for pal in (False, True):
            facts = zv_run.check_result(zv_apply.simulated_check_text(pal))
            self.assertTrue(zv_apply.check_ok(facts)[0], facts["s3"]["verdict"])
            self.assertEqual(zv_apply.camera_system(facts["s3"]), "pal" if pal else "ntsc")


class SystemGate(unittest.TestCase):
    def facts(self, pal):
        zv_run.use("check")
        return zv_run.check_result(zv_apply.simulated_check_text(pal))

    def test_every_form_takes_its_own_system_and_refuses_the_other(self):
        for what, steps in zv_apply.STEPS.items():
            if what not in zv_apply.APPLIES:
                continue
            pal_form = what.endswith("pal25")
            for extra in ((), ("active",)):
                plan = ("check",) + tuple(zv_apply.ACTIVE.get(k, k) if extra else k for k in steps)
                gate = zv_apply.system_gate(plan, what)
                ok, text = gate(self.facts(pal_form))
                self.assertTrue(ok, (what, extra, text))
                ok, text = gate(self.facts(not pal_form))
                self.assertFalse(ok, (what, extra))
                self.assertTrue(text.startswith(zv_apply.SYSTEM_STOP), text)

    def test_a_form_without_a_sensor_step_is_not_gated(self):
        for what in ("screen", "hevc25", "burst80", "nr-off"):
            gate = zv_apply.system_gate(("check",) + zv_apply.STEPS[what], what)
            for pal in (False, True):
                self.assertTrue(gate(self.facts(pal))[0], (what, pal))

    def test_a_check_that_is_not_ready_stays_not_ready(self):
        facts = self.facts(False)
        facts["s3"]["ready"] = False
        ok, text = zv_apply.system_gate(("check", "L13", "L5"), "apply")(facts)
        self.assertFalse(ok)
        self.assertFalse(text.startswith(zv_apply.SYSTEM_STOP))

    def test_the_other_system_stops_the_session_at_the_check_with_nothing_written(self):
        for what, camera_is_pal in (("apply", True), ("apply4224", True), ("applypal25", False), ("apply4224pal25", False)):
            plan = ("check",) + zv_apply.STEPS[what]
            osn, ad = zv_apply.engine(gate=zv_apply.system_gate(plan, what))
            with zv_apply.simulated_check(pal=camera_is_pal):
                libs = osn.libraries(list(plan), ad)
                s, sim, stopped = osn.simulate(list(plan), libs, ad)
            rec = s.results["one_session"]
            self.assertTrue(stopped and zv_apply.SYSTEM_STOP in stopped, (what, stopped))
            self.assertEqual((rec["stopped_at"], rec["done"], sim.loads), (1, 0, 1), what)     # only the read-only check's library was ever loaded
            self.assertNotIn("undo", rec)


class PutBackMap(unittest.TestCase):
    def test_every_apply_step_maps_into_its_forms_own_put_back(self):
        for what, back in zv_apply.APPLIES.items():
            for steps, put in ((zv_apply.STEPS[what], zv_apply.STEPS[back]), (zv_apply.STEPS["screen"], zv_apply.STEPS["screen-putback"])):
                undo = zv_apply.undo_map(steps)
                self.assertEqual([undo[k] for k in reversed(steps)], list(put), what)

    def test_the_option_steps(self):
        want = {"J19": "K20", "R19": "R20", "L19": "L20", "I19": "I20", "H19": "H20", "T16": "T17", "d37": "d38", "B5": "B6", "X5": "X6",
                "V16": "V17", "Y16": "Y17", "U16": "U17", "Z16": "Z17"}
        for k, b in want.items():
            self.assertEqual(zv_apply.undo_step(k), b, k)

    def test_a_put_back_or_a_check_has_no_put_back(self):
        for k in ("L14", "M20", "K20", "d36", "d38", "check", "nope"):
            self.assertIsNone(zv_apply.undo_step(k), k)
        self.assertEqual(zv_apply.undo_map(("check", "d36", "d37")), {"d37": "d38"})
        self.assertEqual(zv_apply.undo_map(zv_apply.STEPS["putback"]), {})


class PutBackInTheSession(unittest.TestCase):
    def run_plan(self, what, stop_key, undo=True, outcome="NOTHING WRITTEN", others="DONE"):
        plan = ("check",) + zv_apply.STEPS[what] + zv_apply.STEPS["screen"]
        umap = zv_apply.undo_map(plan) if undo else {}
        osn, ad = zv_apply.engine()
        judge = lambda step, facts: (False, outcome, outcome == "A STEP FAILED AND ITS UNDO DID NOT COMPLETE") if step == stop_key else (True, others, False)
        with zv_apply.simulated_check(pal=what.endswith("pal25")):
            libs = osn.libraries(list(plan) + list(umap.values()), ad)
            s, sim, stopped = osn.simulate(list(plan), libs, ad, judge=judge, undo=umap)
        return plan, s.results["one_session"], sim, stopped

    def test_a_refusing_sensor_step_puts_back_the_buffer_and_the_planes(self):
        plan, rec, sim, stopped = self.run_plan("apply4224", "H5")
        self.assertEqual(rec["stopped_at"], plan.index("H5") + 1)
        self.assertEqual(rec["undo"]["plan"], ["N17", "L14"])
        self.assertTrue(rec["undo"]["complete"] and "were put back" in stopped, stopped)
        self.assertEqual(sim.loads, plan.index("H5") + 1 + 2)                # check, L13, N16, H5, then N17, L14; K16 and later never sent

    def test_the_last_step_refusing_puts_back_everything_in_the_kits_order(self):
        plan, rec, sim, stopped = self.run_plan("apply", "C19")
        self.assertEqual(rec["undo"]["plan"], ["S17"] + list(zv_apply.STEPS["putback"]))

    def test_the_first_write_refusing_has_nothing_to_put_back(self):
        plan, rec, sim, stopped = self.run_plan("apply", "L13")
        self.assertNotIn("undo", rec)
        self.assertEqual(sim.loads, 2)

    def test_steps_applied_before_the_session_stay(self):
        plan, rec, sim, stopped = self.run_plan("apply", "M19", others="NOTHING TO DO")
        self.assertNotIn("undo", rec)

    def test_a_failed_undo_inside_a_step_is_a_hard_stop_and_nothing_more_is_sent(self):
        plan, rec, sim, stopped = self.run_plan("apply", "L16", outcome="A STEP FAILED AND ITS UNDO DID NOT COMPLETE")
        self.assertNotIn("undo", rec)
        self.assertEqual(sim.loads, plan.index("L16") + 1)

    def test_without_the_map_the_session_stops_as_before(self):
        plan, rec, sim, stopped = self.run_plan("apply", "L16", undo=False)
        self.assertNotIn("undo", rec)
        self.assertEqual(sim.loads, plan.index("L16") + 1)
        self.assertTrue(stopped.endswith("the steps after it were not sent"), stopped)


class HotPixelFixInTheSameSession(unittest.TestCase):
    """--ddx adds the open-gate dead/hot-pixel fix (ddxbase_zv_v1) to an open-gate apply or put back."""
    TOOL = ROOT / "windows/tools/camera_tests/CT6_memory_read_check/zv_apply.py"

    def plan(self, *args):
        import subprocess
        r = subprocess.run([sys.executable, "-I", "-B", str(self.TOOL), *args, "--dry-run"], capture_output=True, text=True, encoding="utf8", errors="replace")
        order = [ln.split()[1] for ln in r.stdout.splitlines() if ln.startswith("  ") and ln.split() and ln.split()[0].rstrip(".").isdigit() and ln.split()[0].endswith(".")]
        return r, order

    def test_the_pal_launchers_plan(self):
        r, order = self.plan("applypal25", "--active", "--ddx")
        self.assertEqual(r.returncode, 0, r.stdout[-400:] + r.stderr[-400:])
        self.assertEqual(order, ["check", "L13", "X5", "L16", "M19", "S16", "C19", "b15", "a16", "b16"])       # the generic READY gate stays first
        self.assertNotIn("FAIL", r.stdout)
        r, order = self.plan("putbackpal25", "--active", "--ddx")
        self.assertEqual(r.returncode, 0, r.stdout[-400:] + r.stderr[-400:])
        self.assertEqual(order, ["b17", "a17", "C20", "S17", "M20", "L17", "X6", "L14"])

    def test_the_put_back_of_a_stopped_apply_takes_the_commit_word_out_first(self):
        plan = ("check",) + zv_apply.STEPS["applypal25"] + zv_apply.STEPS["screen"] + zv_apply.STEPS["ddxbase"]
        undo = zv_apply.undo_map(plan)
        self.assertEqual([undo[k] for k in reversed(plan) if k in undo][:2], ["b17", "a17"])
        self.assertNotIn("b15", undo)

    def test_on_its_own_it_keeps_its_own_check_first_and_needs_a_state_for_the_option(self):
        self.assertEqual(zv_apply.plan_for(zv_apply.STEPS["ddxbase"], True), ("b15", "a16", "b16"))
        r, _ = self.plan("screen", "--ddx")
        self.assertNotEqual(r.returncode, 0)


if __name__ == "__main__":
    unittest.main()
