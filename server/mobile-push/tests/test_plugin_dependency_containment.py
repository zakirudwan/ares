import re
from pathlib import Path

MOBILE_PUSH = Path(__file__).resolve().parents[1]
PLUGIN_YAML = MOBILE_PUSH / "plugin.yaml"
PYPROJECT = MOBILE_PUSH / "pyproject.toml"
RELAY_INSTALL = MOBILE_PUSH.parent / "ares-push-relay" / "install.sh"
WORKFLOW = MOBILE_PUSH.parent.parent / ".github" / "workflows" / "native-server.yml"


def _version_tuple(version):
    parts = version.split(".")
    assert parts and all(part.isdigit() for part in parts), version
    return tuple(int(part) for part in parts)


def _parse_constraints(spec):
    constraints = []
    for raw in spec.split(","):
        match = re.fullmatch(
            r"(==|!=|>=|<=|>|<)\s*([0-9]+(?:\.[0-9]+)*)", raw.strip()
        )
        assert match is not None, f"unsupported constraint {raw!r}"
        constraints.append((match.group(1), _version_tuple(match.group(2))))
    return constraints


def _satisfies(version, spec):
    value = _version_tuple(version)
    for op, bound in _parse_constraints(spec):
        if op == "==":
            ok = value == bound
        elif op == "!=":
            ok = value != bound
        elif op == ">=":
            ok = value >= bound
        elif op == "<=":
            ok = value <= bound
        elif op == ">":
            ok = value > bound
        elif op == "<":
            ok = value < bound
        else:
            raise AssertionError(f"unsupported operator {op!r}")
        if not ok:
            return False
    return True


def _plugin_ranges():
    text = PLUGIN_YAML.read_text(encoding="utf-8")
    match = re.search(r"(?ms)^python_dependencies:\s*\n((?:[ \t]+-.*\n?)+)", text)
    assert match is not None, "python_dependencies missing from plugin.yaml"
    entries = re.findall(
        r"^\s*-\s*[\"']?([^\s\"']+)[\"']?\s*$", match.group(1), re.MULTILINE
    )
    ranges = {}
    for entry in entries:
        requirement = re.fullmatch(r"([A-Za-z0-9_.-]+)(.+)", entry)
        assert requirement is not None, f"unsupported requirement {entry!r}"
        name = requirement.group(1)
        spec = requirement.group(2).strip()
        assert name not in ranges, f"duplicate plugin dependency {name}"
        ranges[name] = spec
    return ranges


def _pyproject_pins():
    text = PYPROJECT.read_text(encoding="utf-8")
    match = re.search(r"(?ms)^dependencies\s*=\s*\[(.*?)\]", text)
    assert match is not None, "project dependencies missing from pyproject.toml"
    entries = re.findall(r"[\"']([^\"']+)[\"']", match.group(1))
    pins = {}
    for entry in entries:
        pin = re.fullmatch(r"([A-Za-z0-9_.-]+)==([^=]+)", entry.strip())
        assert pin is not None, f"not an exact pin: {entry!r}"
        name = pin.group(1)
        assert name not in pins, f"duplicate pyproject pin {name}"
        pins[name] = pin.group(2)
    return pins


def _pyproject_test_pins():
    text = PYPROJECT.read_text(encoding="utf-8")
    section = re.search(
        r"(?ms)^\[project\.optional-dependencies\]\s*\n(.*?)(?=^\[|\Z)", text
    )
    assert section is not None, "optional dependencies missing from pyproject.toml"
    match = re.search(r"(?ms)^test\s*=\s*\[(.*?)\]", section.group(1))
    assert match is not None, "test extra missing from pyproject.toml"
    entries = re.findall(r"[\"']([^\"']+)[\"']", match.group(1))
    pins = {}
    for entry in entries:
        pin = re.fullmatch(r"([A-Za-z0-9_.-]+)==([^=]+)", entry.strip())
        assert pin is not None, f"not an exact pin: {entry!r}"
        name = pin.group(1)
        assert name not in pins, f"duplicate pyproject pin {name}"
        pins[name] = pin.group(2)
    return pins


def _relay_pins():
    lines = RELAY_INSTALL.read_text(encoding="utf-8").splitlines()
    start = next(
        (index for index, line in enumerate(lines) if "pip install" in line),
        None,
    )
    assert start is not None, "pip install missing from relay install.sh"
    command = [lines[start]]
    index = start
    while command[-1].rstrip().endswith("\\"):
        index += 1
        command.append(lines[index])
    entries = re.findall(
        r"[\"']([A-Za-z0-9_.-]+==[^\"']+)[\"']", "\n".join(command)
    )
    pins = {}
    for entry in entries:
        pin = re.fullmatch(r"([A-Za-z0-9_.-]+)==([^=]+)", entry)
        assert pin is not None, f"not an exact relay pin: {entry!r}"
        name = pin.group(1)
        assert name not in pins, f"duplicate relay pin {name}"
        pins[name] = pin.group(2)
    return pins


def _workflow_server_install_line():
    lines = WORKFLOW.read_text(encoding="utf-8").splitlines()
    start = next(
        (index for index, line in enumerate(lines) if line.rstrip() == "  server:"),
        None,
    )
    assert start is not None, "server job missing from native-server.yml"
    server_lines = []
    for line in lines[start + 1 :]:
        if re.match(r"^  [A-Za-z0-9_.-]+:\s*$", line):
            break
        server_lines.append(line)
    install_lines = [line for line in server_lines if "pip install" in line]
    assert len(install_lines) == 1, "expected one pip install line in server job"
    return install_lines[0]


def test_all_four_pyproject_pins_are_contained_by_plugin_ranges():
    ranges = _plugin_ranges()
    pins = _pyproject_pins()
    assert len(pins) == 4
    for name, version in pins.items():
        assert name in ranges, f"{name} missing from plugin.yaml"
        assert _satisfies(version, ranges[name]), (
            f"{name}=={version} is not contained by {ranges[name]}"
        )


def test_relay_cryptography_pin_matches_pyproject():
    project = _pyproject_pins()
    relay = _relay_pins()
    assert "cryptography" in project
    assert "cryptography" in relay
    assert relay["cryptography"] == project["cryptography"]


def test_cryptography_range_boundaries_and_not_an_exact_pin():
    ranges = _plugin_ranges()
    spec = ranges["cryptography"]
    assert not spec.lstrip().startswith("==")
    assert all(op != "==" for op, _ in _parse_constraints(spec))
    assert not _satisfies("52.0", spec)
    assert not _satisfies("43.0.0", spec)
    assert not _satisfies("43.9.9", spec)
    assert _satisfies("50.0.2", spec)


def test_workflow_install_has_no_duplicate_pins():
    install_line = _workflow_server_install_line()
    assert "-e 'server/mobile-push[test]'" in install_line
    pins = re.findall(r"[A-Za-z0-9_.-]+==[^\s'\"]+", install_line)
    assert pins == [], f"duplicate pins in workflow install: {pins}"


def test_all_relay_pins_match_pyproject():
    project = {
        **_pyproject_pins(),
        **_pyproject_test_pins(),
    }
    relay = _relay_pins()
    assert set(relay) == {"pywebpush", "cryptography", "dnspython", "requests"}
    for name, version in relay.items():
        assert name in project, f"{name} missing from pyproject.toml"
        assert version == project[name], (
            f"{name} relay pin {version} != pyproject {project[name]}"
        )
