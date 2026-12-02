#!/usr/bin/env python3
"""Run UsageBar's macOS suites and write a browsable, self-contained results directory."""
import argparse
import hashlib
import html
import os
import platform
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET
from datetime import datetime
from pathlib import Path
from urllib.parse import quote

ROOT = Path(__file__).resolve().parent.parent
PREVIEW_URL = "https://github.com/Harmon96/usagebar-for-codex/releases/download/v1.0.0-preview.1/UsageBar.dmg"
PREVIEW_SHA256 = "bdd1c91bea1412580a0b40f6b81e766fe55d8e9d7b7c91230f9a7b5880b46203"
STATE_LABELS = {"pass": "통과", "fail": "실패", "blocked": "선행 검사 실패", "running": "진행 중", "skip": "건너뜀", "interrupted": "중단"}


def command(log, args, *, cwd=ROOT, env=None):
    args = list(map(str, args))
    print("$ " + shlex.join(args), file=log, flush=True)
    subprocess.run(args, cwd=cwd, env=env, stdout=log, stderr=subprocess.STDOUT, check=True)


def swift_cases(folder):
    cases = []
    for xml in sorted(folder.glob("swift-tests*.xml")):
        for item in ET.parse(xml).iter("testcase"):
            outcome = "pass"
            details = []
            for child in item:
                if child.tag in ("error", "failure"):
                    outcome = "fail"
                    details.append((child.get("message") or "") + "\n" + (child.text or ""))
                elif child.tag == "skipped" and outcome != "fail":
                    outcome = "skip"
            cases.append((item.get("classname", ""), item.get("name", ""), outcome, "\n".join(details).strip()))
    return cases


def test_swift(log, folder):
    args = ["swift", "test", "--configuration", "debug", "--xunit-output", folder / "swift-tests.xml"]
    developer = Path(subprocess.check_output(["xcode-select", "-p"], text=True).strip())
    if developer.name == "CommandLineTools":
        frameworks = developer / "Library/Developer/Frameworks"
        plugins = developer / "usr/lib/swift/host/plugins/testing"
        args.extend(["-Xswiftc", "-F", "-Xswiftc", frameworks,
                     "-Xswiftc", "-Xfrontend", "-Xswiftc", "-disable-cross-import-overlays",
                     "-Xswiftc", "-Xfrontend", "-Xswiftc", "-plugin-path", "-Xswiftc", "-Xfrontend", "-Xswiftc", plugins,
                     "-Xlinker", "-rpath", "-Xlinker", frameworks])
    images = folder / "images"
    images.mkdir()
    command(log, args, env=dict(os.environ, USAGEBAR_TEST_ARTIFACTS=str(images)))
    outcomes = [case[2] for case in swift_cases(folder)]
    if "fail" in outcomes:
        raise ValueError("Swift 결과 XML에 실패한 테스트가 있습니다.")
    if "pass" not in outcomes:
        raise ValueError("Swift 결과 XML에 실행을 마친 테스트가 없습니다.")


def build_dmg(log, folder, number):
    # build-dmg.sh writes dist/ relative to its checkout. Keep existing developer builds intact.
    with tempfile.TemporaryDirectory(prefix="usagebar-test-build-") as tmp:
        source = Path(tmp)
        for name in ("Sources", "Resources", "scripts"):
            shutil.copytree(ROOT / name, source / name)
        for name in ("Package.swift", "LICENSE", "THIRD_PARTY_NOTICES.md"):
            shutil.copy2(ROOT / name, source / name)
        # SwiftPM resolves the test target when it reads the package manifest.
        shutil.copytree(ROOT / "Tests/CodexUsageMenuBarTests", source / "Tests/CodexUsageMenuBarTests")
        args = ["zsh", "scripts/build-dmg.sh", "--local", "--arch", "universal"]
        if number is not None:
            args.extend(["--build-number", number])
        command(log, args, cwd=source)
        shutil.copy2(source / "dist/UsageBar-local.dmg", folder / "UsageBar-local.dmg")


def test_upgrade(log, candidate, provided):
    with tempfile.TemporaryDirectory(prefix="usagebar-test-preview-") as tmp:
        previous = Path(tmp) / "UsageBar-preview.1.dmg"
        if provided is None:
            command(log, ["curl", "-qfsSL", "--retry", "3", "--connect-timeout", "15",
                          "--max-time", "120", PREVIEW_URL, "-o", previous])
        else:
            shutil.copyfile(provided, previous)
        digest = hashlib.sha256(previous.read_bytes()).hexdigest()
        if digest != PREVIEW_SHA256:
            raise ValueError("preview.1 DMG의 SHA-256이 일치하지 않습니다: " + digest)
        print("preview.1 SHA-256 " + digest, file=log, flush=True)
        command(log, ["bash", "Tests/Distribution/smoke-installed-app.sh", candidate, previous])


def badge(state):
    return f'<span class="{state}">{STATE_LABELS[state]}</span>'


def write_report(folder, stages, finished=False):
    escape = html.escape
    passed = sum(stage["state"] == "pass" for stage in stages)
    overall = "running"
    if finished:
        overall = "pass" if passed == len(stages) else "fail"
    if any(stage["state"] == "interrupted" for stage in stages):
        overall = "interrupted"
    content = [
        '<!doctype html><html lang="ko"><meta charset="utf-8"><meta name="viewport" content="width=device-width">',
        '<title>UsageBar 테스트 결과</title><style>body{font:16px/1.6 system-ui,sans-serif;max-width:62rem;'
        'margin:2rem auto;padding:0 1rem;color:#1f2937}h1,h2{line-height:1.2}table{border-collapse:collapse;width:100%}'
        'td,th{text-align:left;border-bottom:1px solid #ddd;padding:.4rem}details{margin:.5rem 0}'
        '.pass{color:#176238}.fail,.blocked,.interrupted{color:#a12127}.running,.skip{color:#66500d}pre{white-space:pre-wrap;'
        'overflow-wrap:anywhere}figure{display:inline-block;text-align:center;margin:.4rem}img{image-rendering:pixelated}'
        '</style><main><h1>UsageBar 테스트 결과</h1>',
        f'<p>{badge(overall)} · 통과한 검사 {passed}/{len(stages)} · '
        f'{escape(platform.system())} {escape(platform.machine())} · {datetime.now().astimezone():%Y-%m-%d %H:%M:%S %z}</p>',
        '<p>이 결과는 위에 표시된 Mac에서 실행한 검사입니다. 네이티브 Intel 호환성은 GitHub Actions의 Intel 작업에서 확인할 수 있습니다.</p>',
        '<table><thead><tr><th>검사</th><th>결과</th><th>시간</th><th>기록</th></tr></thead><tbody>',
    ]
    for stage in stages:
        content.append(f'<tr><td>{escape(stage["name"])}</td><td>{badge(stage["state"])}</td>'
                       f'<td>{stage["seconds"]:.1f}초</td><td><a href="{stage["log"]}">로그</a></td></tr>')
    content.append('</tbody></table>')
    try:
        cases = swift_cases(folder)
    except (ET.ParseError, OSError):
        cases = []
        content.append('<p>Swift 결과 XML을 읽지 못했습니다. Swift 테스트 로그에서 오류를 확인하세요.</p>')
    if cases:
        labels = {"pass": "통과", "fail": "실패", "skip": "건너뜀"}
        counts = " · ".join(f"{label} {sum(c[2] == key for c in cases)}" for key, label in labels.items())
        content.append(f'<h2>Swift 테스트 {len(cases)}개</h2><p>{counts}</p>')
        for suite in sorted({case[0] for case in cases}):
            members = [case for case in cases if case[0] == suite]
            opened = " open" if any(c[2] == "fail" for c in members) else ""
            content.append(f'<details{opened}><summary>{escape(suite or "Swift Testing")} ({len(members)})</summary><ul>')
            for _, name, outcome, detail in members:
                message = f'<pre>{escape(detail)}</pre>' if detail else ""
                content.append(f'<li>{badge(outcome)} · {escape(name)}{message}</li>')
            content.append('</ul></details>')
        for xml in sorted(folder.glob("swift-tests*.xml")):
            content.append(f'<a href="{quote(xml.name)}">{escape(xml.name)}</a> ')
    poses = {"idle": "대기", "walking": "걷기", "grooming": "그루밍", "rolling": "뒹굴기",
             "chasing": "쫓기", "carried": "들기", "petted": "쓰다듬기"}
    images = sorted((folder / "images").glob("cat-*.png"))
    if images:
        content.append('<h2>고양이 동작</h2>')
        for image in images:
            label = escape(poses.get(image.stem[4:], image.stem[4:]))
            url = "images/" + quote(image.name)
            content.append(f'<figure><a href="{url}"><img src="{url}" alt="{label}" width="96"></a>'
                           f'<figcaption>{label}</figcaption></figure>')
    content.append('</main></html>')
    temp = folder / "index.tmp"
    temp.write_text("\n".join(content), encoding="utf-8")
    temp.replace(folder / "index.html")


def run_stages(folder, steps):
    stages = []
    results = {}
    for key, name, depends, action in steps:
        log_path = folder / (key + ".log")
        stage = {"name": name, "log": log_path.name, "state": "running", "seconds": 0}
        stages.append(stage)
        print(f"▶ {name}", flush=True)
        write_report(folder, stages)
        started = time.monotonic()
        with log_path.open("w", encoding="utf-8") as log:
            if depends and results[depends] != "pass":
                print(f"선행 검사 {depends} 단계에서 실패했습니다.", file=log)
                stage["state"] = "blocked"
            else:
                try:
                    action(log)
                    stage["state"] = "pass"
                except KeyboardInterrupt:
                    print("실행이 중단됐습니다. 이후 검사는 실행하지 않았습니다.", file=log)
                    stage["state"] = "interrupted"
                except (OSError, ValueError, subprocess.CalledProcessError, ET.ParseError) as error:
                    print(str(error), file=log)
                    stage["state"] = "fail"
        stage["seconds"] = time.monotonic() - started
        results[key] = stage["state"]
        print(f'  {STATE_LABELS[stage["state"]]} ({stage["seconds"]:.1f}초) · {log_path}', flush=True)
        write_report(folder, stages)
        if stage["state"] == "interrupted":
            return False
    write_report(folder, stages, finished=True)
    return all(value == "pass" for value in results.values())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report-dir", type=Path, help="결과를 저장할 새 폴더 (기본 .build/test-results/ 아래)")
    parser.add_argument("--previous-dmg", type=Path, help="미리 받아 둔 공식 v1.0.0-preview.1 DMG")
    parser.add_argument("--build-number", type=int, help="테스트할 앱 번들의 빌드 번호")
    args = parser.parse_args()
    if args.build_number is not None and args.build_number <= 0:
        parser.error("--build-number must be a positive integer")
    if args.report_dir:
        folder = args.report_dir.resolve()
        if folder.exists():
            parser.error("--report-dir must be a new directory")
        folder.mkdir(parents=True)
    else:
        parent = ROOT / ".build/test-results"
        parent.mkdir(parents=True, exist_ok=True)
        prefix = datetime.now().strftime("%Y%m%d-%H%M%S-")
        folder = Path(tempfile.mkdtemp(dir=parent, prefix=prefix))
    print(f'결과 보고서: {folder / "index.html"}', flush=True)
    candidate = folder / "UsageBar-local.dmg"

    def run(*args):
        return lambda log: command(log, args)

    steps = [
        ("runner", "결과 보고서 검사", None,
         run(sys.executable, "-B", "-m", "unittest", "discover", "-s", "Tests/Runner", "-p", "test_*.py", "-v")),
        ("lint", "Swift 포맷 검사", None, run("xcrun", "swift-format", "lint", "--configuration", ".swift-format",
                                          "--recursive", "Sources", "Tests", "Package.swift", "--strict")),
        ("swift", "Swift 테스트", None, lambda log: test_swift(log, folder)),
        ("benchmark", "JSONL 5만 건 집계", None, run("bash", "Tests/Performance/run-collection-benchmark.sh")),
        ("publication", "릴리스 게시 스크립트", None, run("bash", "Tests/Distribution/publish-release.sh")),
        ("build", "Universal DMG 빌드", None, lambda log: build_dmg(log, folder, args.build_number)),
        ("distribution", "설치 이미지 검증", "build", run("zsh", "Tests/Distribution/verify-dmg.sh", candidate)),
        ("upgrade", "첫 설치와 이전 버전 업데이트", "build", lambda log: test_upgrade(log, candidate, args.previous_dmg)),
    ]
    return 0 if run_stages(folder, steps) else 1


if __name__ == "__main__":
    sys.exit(main())
