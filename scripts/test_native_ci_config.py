"""Exercise the actual native CI configuration script in a disposable checkout."""

import os
import re
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class NativeCiConfigurationTest(unittest.TestCase):
    def run_configuration(self, pubspec):
        workflow = (ROOT / ".github/workflows/native-server.yml").read_text()
        script = textwrap.dedent(
            workflow.split("          python3 - <<'PY'\n", 1)[1].split(
                "          PY\n", 1
            )[0]
        )
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "android").mkdir()
            (root / "pubspec.yaml").write_text(pubspec)
            result = subprocess.run(
                [sys.executable, "-c", script],
                cwd=root,
                env={
                    **os.environ,
                    "FLUTTER_ROOT": "/fixture/flutter",
                    "ANDROID_HOME": "/fixture/android",
                },
                capture_output=True,
                text=True,
            )
            properties = root / "android/local.properties"
            return result, properties.read_text() if properties.exists() else None

    def test_native_gradle_receives_the_real_rc_identity(self):
        result, text = self.run_configuration("version: 3.0.0-rc.1+3000\n")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        assert text is not None
        properties = dict(line.split("=", 1) for line in text.splitlines())
        self.assertEqual(properties["flutter.versionCode"], "3000")
        self.assertEqual(properties["flutter.versionName"], "3.0.0-rc.1")
        self.assertEqual(properties["flutter.buildMode"], "debug")
        self.assertEqual(properties["flutter.sdk"], "/fixture/flutter")
        self.assertEqual(properties["sdk.dir"], "/fixture/android")

    def test_native_job_supplies_the_pinned_gradle_without_an_ignored_wrapper(self):
        workflow = (ROOT / ".github/workflows/native-server.yml").read_text()
        wrapper = (ROOT / "android/gradle/wrapper/gradle-wrapper.properties").read_text()
        version = re.search(r"distributionUrl=.*gradle-([\d.]+)-all\.zip", wrapper)
        self.assertIsNotNone(version, "Wrapper must pin a Gradle release")
        assert version is not None
        self.assertIn("gradle/actions/setup-gradle@e8fca55a592a1b6a1217db26eec54c8faaf5aceb # v6", workflow)
        self.assertIn(f"gradle-version: '{version.group(1)}'", workflow)
        self.assertIn("run: gradle :app:testDebugUnitTest", workflow)
        self.assertNotIn("run: ./gradlew", workflow)

    def test_setup_gradle_never_engages_proprietary_caching(self):
        workflow = (ROOT / ".github/workflows/native-server.yml").read_text()
        setup = workflow.split("uses: gradle/actions/setup-gradle@e8fca55a592a1b6a1217db26eec54c8faaf5aceb # v6\n", 1)[1]
        setup = setup.split("      - name:", 1)[0]
        self.assertIn("cache-disabled: true", setup)
        self.assertIn("cache-provider: basic", setup)
        self.assertNotIn("build-scan-terms-of-use-agree", workflow)
        cache = workflow.split("name: Cache open-source Gradle dependencies\n", 1)[1]
        cache = cache.split("      - name:", 1)[0]
        self.assertIn("uses: actions/cache@55cc8345863c7cc4c66a329aec7e433d2d1c52a9 # v6", cache)
        paths = cache.split("path: |\n", 1)[1].split("          key:", 1)[0]
        self.assertEqual(
            {line.strip() for line in paths.splitlines() if line.strip()},
            {"~/.gradle/caches/modules-2", "~/.gradle/wrapper/dists"},
        )
        for build_input in ("android/**/*.gradle*", "android/gradle.properties",
                            "android/gradle/wrapper/gradle-wrapper.properties", "pubspec.lock"):
            self.assertIn(build_input, cache)

    def test_ci_runs_push_relay_transport_regressions(self):
        workflow = (ROOT / ".github/workflows/native-server.yml").read_text()
        self.assertIn("server/mobile-push[test]", workflow)
        pyproject = (ROOT / "server/mobile-push/pyproject.toml").read_text()
        self.assertIn('"requests>=2.32,<3"', pyproject)
        self.assertIn(
            "python -m unittest discover -s server/ares-push-relay/tests",
            workflow,
        )
        self.assertIn("-p test_transport.py", workflow)

    def test_ci_runs_tts_correlation_and_retains_both_native_reports(self):
        workflow = (ROOT / ".github/workflows/native-server.yml").read_text()
        self.assertIn(
            "run: gradle :app:testDebugUnitTest :flutter_tts:testDebugUnitTest",
            workflow,
        )
        self.assertIn(
            "python3 -m unittest scripts.test_prepare_voice_inputs scripts.test_native_ci_config",
            workflow,
        )
        for module in ("app", "flutter_tts"):
            self.assertIn(f"build/{module}/reports/tests/testDebugUnitTest", workflow)
            self.assertIn(f"build/{module}/test-results/testDebugUnitTest", workflow)

    def test_ci_exercises_play_phone_notification_actions(self):
        import base64
        workflow = (ROOT / ".github/workflows/native-server.yml").read_text()
        step = workflow.split("name: Run Play phone notification actions without Android Auto\n", 1)[1]
        step = step.split("      - name:", 1)[0]
        self.assertIn("ARES_PLAY_BUILD: 'true'", step)
        self.assertIn(":app:testDebugUnitTest", step)
        self.assertIn("--tests com.hermesagent.hermes_android.HermesAutoNotificationsTest", step)
        define_match = re.search(r"-Pdart-defines=([A-Za-z0-9+/=]+)", step)
        assert define_match is not None, "Play native test needs the matching Dart define"
        define = define_match.group(1)
        self.assertEqual(base64.b64decode(define).decode(), "ARES_PLAY_BUILD=true")
        self.assertIn("build/native-default", workflow)
        self.assertIn("cp -R build/app/test-results/testDebugUnitTest build/native-default/app", workflow)

    def test_app_and_tts_share_one_robolectric_version(self):
        properties = dict(
            line.split("=", 1)
            for line in (ROOT / "android/gradle.properties").read_text().splitlines()
            if "=" in line and not line.startswith("#")
        )
        self.assertEqual(properties.get("robolectricVersion"), "4.18.1")
        app = (ROOT / "android/app/build.gradle.kts").read_text()
        tts = (ROOT / "android/flutter-tts-patch.gradle").read_text()
        self.assertIn('providers.gradleProperty("robolectricVersion").get()', app)
        self.assertIn("providers.gradleProperty('robolectricVersion').get()", tts)
        self.assertIn('org.robolectric:robolectric:$robolectricVersion', app)
        self.assertIn('org.robolectric:robolectric:${robolectricVersion}', tts)

    def test_ci_caches_robolectric_runtime_downloads_separately_from_gradle(self):
        workflow = (ROOT / ".github/workflows/native-server.yml").read_text()
        marker = "      - name: Cache Robolectric runtimes\n"
        self.assertIn(marker, workflow)
        cache = workflow.split(marker, 1)[1]
        cache = cache.split("      - name:", 1)[0]
        self.assertIn("uses: actions/cache@55cc8345863c7cc4c66a329aec7e433d2d1c52a9 # v6", cache)
        self.assertIn("path: ~/.m2/repository/org/robolectric/android-all-instrumented", cache)
        self.assertIn("key: robolectric-${{ runner.os }}-", cache)
        for source in (
            "android/gradle.properties",
            "android/app/src/test/**",
            "android/flutter_tts_tests/**",
        ):
            self.assertIn(source, cache)
        self.assertLess(
            workflow.index("      - name: Cache Robolectric runtimes"),
            workflow.index("      - name: Run native lifecycle"),
        )

    def test_keystore_material_removed_always(self):
        for name in ("build-apk-rust.yml", "release-apk-rust.yml",
                     "release.yml"):
            workflow = (ROOT / ".github/workflows" / name).read_text()
            lines = workflow.splitlines()
            headers = [i for i, line in enumerate(lines)
                       if line == "      - name: Remove release keystore material"]
            self.assertEqual(len(headers), 1, name)
            start = headers[0]
            # The exact step block: following lines until the next step
            # or job. An always()/rm borrowed from another step or job
            # (the old substring test) must not satisfy this.
            block = []
            for line in lines[start + 1:]:
                if line.startswith("      - ") or re.match(r"^  \S", line):
                    break
                if line.strip():
                    block.append(line)
            self.assertEqual(
                block,
                ["        if: always()",
                 "        run: rm -f release.keystore key.properties"],
                name)
            # Cleanup is the last step of the job that created the
            # keystore: setup precedes it and no step follows it in
            # that job (next non-blank line is a job header or EOF).
            self.assertLess(
                workflow.index("release.keystore"),
                workflow.index("- name: Remove release keystore material"),
                name)
            rest = [line for line in lines[start + 1 + len(block):]
                    if line.strip()]
            if rest:
                self.assertRegex(rest[0], r"^  [a-z][a-z0-9-]*:$", name)

    def test_missing_pubspec_identity_fails_before_writing_properties(self):
        result, text = self.run_configuration("name: hermes_android\n")
        self.assertNotEqual(result.returncode, 0)
        self.assertIsNone(text)


if __name__ == "__main__":
    unittest.main()
