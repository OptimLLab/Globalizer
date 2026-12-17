"""Проверка результатов GlobalizerMCOMain для задач (89) и BNH."""

import argparse
import csv
import math
import re
import subprocess
import tempfile
from pathlib import Path


NUM_WEIGHTS = 30
FRONT_TOLERANCE = 0.05


def expected_objectives(task, x, y):
    if task == "89":
        return (1 + (x - 1) * y**2, y)

    if (x - 5)**2 + y**2 > 25 or (x - 8)**2 + (y + 3)**2 < 7.7:
        return ()
    return (4 * (x**2 + y**2), (x - 5)**2 + (y - 5)**2)


def read_trials(path, task):
    xmax, ymax = (1, 1) if task == "89" else (5, 3)
    points = []
    count = 0
    with path.open(encoding="utf-8", newline="") as stream:
        for count, row in enumerate(csv.reader(stream), 1):
            if len(row) not in (3, 5):
                raise ValueError(f"CSV row {count}: expected 3 or 5 fields, got {row}")
            if not 0 <= int(row[0]) < NUM_WEIGHTS:
                raise ValueError(f"CSV row {count}: invalid weight index {row[0]}")
            x, y = map(float, row[1:3])
            if not (0 <= x <= xmax and 0 <= y <= ymax):
                raise ValueError(f"CSV row {count}: point {(x, y)} is outside the domain")

            expected = expected_objectives(task, x, y)
            actual = tuple(map(float, row[3:]))
            if len(actual) != len(expected) or not all(
                math.isclose(a, e, rel_tol=1e-12, abs_tol=1e-12) for a, e in zip(actual, expected)
            ):
                raise AssertionError(f"CSV row {count} at {(x, y)}: expected {expected}, got {actual}")
            if actual:
                points.append(actual)

    if not points:
        raise AssertionError("No feasible trials in the CSV")
    if task == "bnh" and len(points) == count:
        raise AssertionError("BNH did not exercise an infeasible trial")
    return count, points


def pareto_front(points):
    # При обходе по возрастанию f1 точка входит во фронт, только если улучшает f2.
    front = []
    for f1, f2 in sorted(points):
        if not front or f2 < front[-1][1]:
            front.append((f1, f2))
    return front


def check_count(output, label, expected):
    reported = re.findall(rf"^{label}[ \t]*=[ \t]*(\d+)[ \t]*$", output, re.MULTILINE)
    if reported != [str(expected)]:
        raise AssertionError(f"CSV gives {label} = {expected}. Program output:\n{output}")


def check_run(executable, task, r_local):
    r = "2" if task == "89" else "3"
    print(f"GlobalizerMCOMain {task}, r={r}, rLocal={r_local}", flush=True)
    with tempfile.TemporaryDirectory(prefix="globalizer_mco_") as workdir:
        result = subprocess.run(
            [executable, task, str(NUM_WEIGHTS), "0.02", r, r_local, "trials.csv"],
            cwd=workdir, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, errors="replace", timeout=50,
        )
        if result.returncode:
            raise RuntimeError(f"GlobalizerMCOMain exited with {result.returncode}:\n{result.stdout}")
        count, points = read_trials(Path(workdir) / "trials.csv", task)

    front = pareto_front(points)
    check_count(result.stdout, "Trials", count)
    check_count(result.stdout, "Pareto points", len(front))
    if task == "89":
        # На границе x=0 точный фронт имеет вид (1 - t², t), где 0 <= t <= 1.
        for t in (0.0, 0.5, 1.0):
            distance = min(max(abs(f1 - (1 - t**2)), abs(f2 - t)) for f1, f2 in front)
            if distance > FRONT_TOLERANCE:
                raise AssertionError(f"Front misses t={t}: distance {distance} exceeds {FRONT_TOLERANCE}")
    print(f"{count} trials, {count - len(points)} infeasible, {len(front)} Pareto points")
    return points


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=Path)
    parser.add_argument("task", choices=("89", "bnh"))
    args = parser.parse_args()
    executable = args.executable.resolve()
    one_r = check_run(executable, args.task, "0")
    two_r = check_run(executable, args.task, "1.5")
    if args.task == "89" and one_r == two_r:
        raise AssertionError("Task 89 produced identical feasible trials for rLocal=0 and rLocal=1.5")
