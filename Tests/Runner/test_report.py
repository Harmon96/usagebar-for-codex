import contextlib
import importlib.util
import io
import tempfile
import unittest
from pathlib import Path
from unittest import mock

runner_path = Path(__file__).resolve().parents[2] / "scripts/test-all.py"
spec = importlib.util.spec_from_file_location("usagebar_test_runner", runner_path)
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


class ReportTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.folder = Path(temporary.name)

    def test_failed_build_blocks_dependents_and_runs_independent_suites(self):
        def fail(log):
            raise OSError("build failed")

        independent = mock.Mock()
        dependent = mock.Mock()
        steps = [("build", "빌드", None, fail), ("upgrade", "업데이트", "build", dependent),
                 ("suite", "독립 검사", None, independent)]
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertFalse(runner.run_stages(self.folder, steps))
        dependent.assert_not_called()
        independent.assert_called_once()
        self.assertIn("build failed", (self.folder / "build.log").read_text())
        report = (self.folder / "index.html").read_text()
        self.assertIn("선행 검사 실패", report)
        self.assertIn("통과한 검사 1/3", report)
        for key, *_ in steps:
            self.assertIn(f'href="{key}.log"', report)

    def test_xml_results_escape_fixture_content_and_show_skipped_tests(self):
        (self.folder / "swift-tests.xml").write_text(
            '<testsuites><testsuite><testcase classname="Suite" name="good"/>'
            '<testcase classname="Suite" name="&lt;script&gt;"><failure message="&lt;bad&gt;"/></testcase>'
            '<testcase classname="Suite" name="ignored"><skipped/></testcase></testsuite></testsuites>')
        runner.write_report(self.folder, [])
        report = (self.folder / "index.html").read_text()
        self.assertIn("Swift 테스트 3개", report)
        self.assertIn("통과 1 · 실패 1 · 건너뜀 1", report)
        self.assertIn("&lt;script&gt;", report)
        self.assertIn("&lt;bad&gt;", report)
        self.assertNotIn("<script>", report)

    def test_zero_exit_requires_at_least_one_pass_and_no_xml_failures(self):
        for n, (content, error) in enumerate([
            ("<testcase/><testcase><failure/></testcase>", "실패"),
            ("<testcase><error/></testcase>", "실패"),
            ("<testcase><skipped/></testcase>", "실행을 마친"),
            ("", "실행을 마친"),
            ("<testcase/><testcase><skipped/></testcase>", None),
        ]):
            with self.subTest(content=content):
                folder = self.folder / str(n)
                folder.mkdir()
                (folder / "swift-tests.xml").write_text(f"<testsuite>{content}</testsuite>")
                with mock.patch.object(runner, "command"), mock.patch.object(
                    runner.subprocess, "check_output", return_value="/Applications/Xcode.app/Contents/Developer"
                ):
                    if error:
                        with self.assertRaisesRegex(ValueError, error):
                            runner.test_swift(io.StringIO(), folder)
                    else:
                        runner.test_swift(io.StringIO(), folder)

    def test_interrupted_run_is_marked_in_report(self):
        next_stage = mock.Mock()
        steps = [("build", "빌드", None, mock.Mock(side_effect=KeyboardInterrupt)),
                 ("upgrade", "업데이트", None, next_stage)]
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertFalse(runner.run_stages(self.folder, steps))
        next_stage.assert_not_called()
        report = (self.folder / "index.html").read_text()
        self.assertIn('<span class="interrupted">중단</span>', report)
        self.assertIn("네이티브 Intel", report)

    def test_upgrade_rejects_an_unverified_previous_image_before_launch(self):
        corrupted = self.folder / "preview.dmg"
        corrupted.write_bytes(b"not the published image")
        with mock.patch.object(runner, "command") as command:
            with self.assertRaisesRegex(ValueError, "SHA-256"):
                runner.test_upgrade(io.StringIO(), self.folder / "candidate.dmg", corrupted)
            command.assert_not_called()

    def test_directory_option_preserves_existing_reports(self):
        marker = self.folder / "index.html"
        marker.write_text("previous run")
        with mock.patch("sys.argv", ["test-all.py", "--report-dir", str(self.folder)]):
            with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                runner.main()
        self.assertEqual(marker.read_text(), "previous run")
