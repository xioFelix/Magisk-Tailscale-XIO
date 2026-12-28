"""Run the Release workflow's time calculations offline with a fixed UTC clock."""

import os
import subprocess
import tempfile
from pathlib import Path

import yaml


WORKFLOWS = Path(__file__).resolve().parents[2] / ".github/workflows"
WINDOW = 6 * 3600


def workflow(name):
    # Keep "on" and expressions as strings rather than YAML 1.1 booleans.
    return yaml.load((WORKFLOWS / name).read_text(), Loader=yaml.BaseLoader)


def run(step, now, *, early=False, **values):
    with tempfile.TemporaryDirectory() as tmp:
        output = Path(tmp) / "output"
        env = dict(PATH=os.environ["PATH"], RUNNER_TEMP=tmp, GITHUB_RUN_ID="1",
                   GITHUB_OUTPUT=str(output), GITHUB_STEP_SUMMARY=str(Path(tmp) / "summary"),
                   NOW=str(now), **{k: str(v) for k, v in values.items()})
        clock = 'date() { if [[ "$*" == "-u +%s" ]]; then echo "$NOW"; else command date "$@"; fi; }\n'
        proc = subprocess.run(["bash", "-eo", "pipefail", "-c", clock + step["run"]],
                              cwd=tmp, env=env, text=True, capture_output=True)
        if early:
            assert proc.returncode == 1 and "too early" in proc.stdout, proc
        else:
            proc.check_returncode()
        return dict(line.split("=", 1) for line in output.read_text().splitlines()) if output.exists() else {}


def main():
    release = workflow("release.yml")
    worker = workflow("release-check.yml")
    slots = []
    for rule in release["on"]["schedule"]:
        minute, hours, *days = rule["cron"].split()
        assert days == ["*"] * 3
        slots.extend((int(h), int(minute)) for h in hours.split(","))
    assert sorted(slots) == [(h, m) for h in range(24) for m in (13, 43)]

    # Waiting for an environment must never hold the publication lock.
    jobs = release["jobs"]
    check = worker["jobs"]
    assert set(worker["on"]) == {"workflow_call"}
    assert "concurrency" not in release and "concurrency" not in worker
    assert "concurrency" not in check["delay"] and "environment" not in check["release"]
    assert check["release"]["concurrency"]["queue"] == "max"
    assert check["delay"]["environment"]["deployment"] == "false"
    assert not ({"force", "tailscale_version"} & set(jobs["later"]["with"]))
    assert not ({"force", "tailscale_version"} & set(jobs["next"]["with"]))

    reserve = {s["id"]: s for s in jobs["reserve"]["steps"]}
    select = next(s for s in check["release"]["steps"] if s.get("id") == "window")
    delay = check["delay"]["steps"][0]
    later = jobs["later"]["strategy"]["matrix"]["include"]
    assert [(int(s["slot"]), int(s["hours"])) for s in later] == [(2, 6), (3, 12)]
    # Cross midnight on 1 January 2027 and both sides of every hour boundary.
    for hour in range(7):
        for offset in (-1, 0, 1):
            now = 1798761600 + 3600 * hour + offset
            anchor = int(run(reserve["window"], now)["start"])
            assert anchor == now // WINDOW * WINDOW
            hours = int(run(reserve["reserve"], now, START=anchor)["hours"])
            assert 1 <= hours <= 6
            for slot in range(1, 4):
                target = anchor + slot * WINDOW
                actual = now + hours * 3600 + (slot - 1) * WINDOW
                assert target <= actual < target + 3600
                args = dict(ANCHOR=anchor, SLOT=slot, HOURS=hours if slot == 1 else 6 * (slot - 1))
                run(delay, target - 1, early=True, **args)
                run(delay, actual, **args)
                assert int(run(select, actual, SLOT=slot)["start"]) == target
    print("Release schedule passed (48 daily slots, 21 boundary times, 63 follow-ups).")


if __name__ == "__main__":
    main()
