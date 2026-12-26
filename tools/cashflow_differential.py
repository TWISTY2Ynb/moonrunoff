"""Public CLI vs independent exact-rational cashflow oracle (stdlib only).

Seeded, synthetic data; no private or upstream fixtures. The oracle computes
unconditional development weights, NOT the implementation's remaining budget.
All checks use explicit failures and remain active under python -O.
"""
import argparse
from fractions import Fraction as Q
import json
import math
from pathlib import Path
import random
import subprocess

ROOT = Path(__file__).resolve().parents[1]
SEED = 20261205


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def reference(request):
    rows = request["triangle"]
    n = len(rows)
    factors = list(map(Q, request.get("factors", [])))
    if not factors:
        for age in range(n - 1):
            pairs = [row for row in rows if len(row) > age + 1 and row[age] > 0]
            factors.append(sum(Q(row[age + 1]) for row in pairs)
                           / sum(Q(row[age]) for row in pairs))
    cdf = [Q(request.get("tail", 1))]
    for factor in reversed(factors):
        cdf.insert(0, factor * cdf[0])
    latest = [Q(row[-1]) for row in rows]
    origin_cdf = list(reversed(cdf))
    method = request.get("estimator", "chain-ladder")
    if method == "chain-ladder":
        ultimate = [x * f for x, f in zip(latest, origin_cdf)]
    else:
        if method == "cape-cod":
            exposures = list(map(Q, request["exposure"]))
            rate = sum(latest) / sum(x / f for x, f in zip(exposures, origin_cdf))
            ultimate = [rate * x for x in exposures]
        else:
            ultimate = list(map(Q, request["prior"]))
        for _ in range(request.get("iterations", 2) if method == "benktander" else 1):
            ultimate = [x + u * (1 - 1 / f)
                        for x, u, f in zip(latest, ultimate, origin_cdf)]
    payments = {}
    for i, (x, u, f) in enumerate(zip(latest, ultimate, origin_cdf)):
        age = n - i - 1
        remaining = 1 - 1 / f
        if not remaining:
            continue
        previous = 1 / f
        for development in range(age + 1, n):
            fraction = 1 / cdf[development]
            payments[i, development, False] = (u - x) * (fraction - previous) / remaining
            previous = fraction
        if request.get("tail", 1) > 1:
            payments[i, n, True] = (u - x) * (1 - previous) / remaining
    return ultimate, payments


def cases():
    rng = random.Random(SEED)
    sample = [[1, 1.001, 1.1011, 1.1011], [1, 1.001, 1.1011], [1, 1.001], [1]]
    bases = [{"triangle": sample}, {"triangle": sample, "factors": [1.001, 1.1, 1]}]
    # One small nonzero payment or tail must not disappear into a larger one.
    for factors, tail in (([1.0000000000000002, 1.1], 1),
                          ([1.01, 1], 1.00000000001),
                          ([1.1, 1.2], 1.0000000000000002)):
        bases.append(dict(triangle=[[1, 1, 1], [1, 1], [1]], factors=factors, tail=tail))
    for scale in (1e-200, 1e-12, 1.0, 1e12, 1e200):
        for tail in (1, 1.0000000000000002, 1.1):
            for n in (2, 4, 8):
                rows = []
                for i in range(n):
                    row = []
                    total = 0
                    for _ in range(n - i):
                        total += rng.randint(1, 100)
                        row.append(total * scale)
                    rows.append(row)
                factors = [rng.choice((1.0, 1.001, 1.1, 1.5)) for _ in range(n - 1)]
                factors[-1] = 1.0
                bases.append(dict(triangle=rows, factors=factors, tail=tail))
    # Maximum supported geometry, long flat suffix and near-unit factors.
    for factors in ([1.001] * 63 + [1.0] * 64,
                    [1.0000000000000002] * 127,
                    [1.0] * 127):
        bases.append(dict(triangle=[[1] * (128 - i) for i in range(128)], factors=factors))
    for method in ("bornhuetter-ferguson", "benktander"):
        req = dict(triangle=[[1, 2], [10**16]], estimator=method, prior=[0, 2])
        if method == "benktander":
            req["iterations"] = 1
        yield req
    for base in bases:
        latest = [row[-1] for row in base["triangle"]]
        for method in ("chain-ladder", "bornhuetter-ferguson", "benktander", "cape-cod"):
            req = dict(base, estimator=method)
            if method in ("bornhuetter-ferguson", "benktander"):
                req["prior"] = [2 * x for x in latest]
            if method == "benktander":
                req["iterations"] = 3
            if method == "cape-cod":
                req["exposure"] = [2 * x for x in latest]
            yield req


def nonnegative(value):
    return type(value) in (int, float) and math.isfinite(value) and value >= 0


def verify(request, got):
    ultimate, expected = reference(request)
    n = len(ultimate)
    require(got["schema"] == "moonrunoff/v1", "schema changed")
    require(got["estimator"] == request.get("estimator", "chain-ladder"), "wrong estimator")
    require(len(got["origins"]) == n, "origin count")
    by_origin = [[] for _ in range(n)]
    actual = {}
    for payment in got["payments"]:
        i, age, tail = payment["origin"], payment["age"], payment["is_tail"]
        require(type(i) is int and type(age) is int and type(tail) is bool
                and type(payment["calendar"]) is int, "invalid payment coordinates")
        key = i, age, tail
        amount = payment["amount"]
        require(key not in actual and key in expected, "unexpected/duplicate payment")
        require(payment["calendar"] == i + age and i + age >= n, "calendar geometry")
        require(nonnegative(amount), "negative/nonfinite payment")
        if expected[key] == 0:
            require(amount == 0, "zero-weight payment received rounding drift")
        actual[key] = amount
        by_origin[i].append(amount)
    # Compare to each payment, not the potentially much larger paid balance.
    require(actual.keys() == expected.keys(), "missing payment")
    for key, want in expected.items():
        require(math.isclose(actual[key], float(want), rel_tol=5e-11),
                (key, actual[key], float(want)))
    for i, (row, want) in enumerate(zip(got["origins"], ultimate)):
        require(type(row["origin"]) is int and type(row["age"]) is int, "invalid origin coordinates")
        require(all(nonnegative(row[k]) for k in ("latest", "ultimate", "reserve")), "invalid amount")
        scale = max(abs(float(want)), abs(row["latest"]), 1e-300)
        require(row["origin"] == i and row["age"] == n - i - 1, "origin geometry")
        require(abs(row["ultimate"] - float(want)) <= 5e-11 * scale, "ultimate oracle mismatch")
        latest = Q(request["triangle"][i][-1])
        require(row["latest"] == float(latest), "latest mismatch")
        require(math.isclose(row["reserve"], float(want - latest), rel_tol=5e-11),
                ("reserve oracle mismatch", i, row["reserve"], float(want - latest)))
        reserve_scale = row["reserve"]
        require(abs(math.fsum(by_origin[i]) - row["reserve"]) <= 5e-13 * reserve_scale,
                ("origin budget mismatch", i))
    reserve = math.fsum(row["reserve"] for row in got["origins"])
    require(abs(math.fsum(actual.values()) - reserve) <= 5e-13 * max(reserve, 1e-300), "payment total")
    for field in ("latest", "ultimate", "reserve"):
        total = got["total_" + field]
        want = math.fsum(row[field] for row in got["origins"])
        require(nonnegative(total) and float(total) == want, ("report total", field))
    return len(expected)


def check_aggregation(target):
    # Unit factors and tail=2 make every reserve equal to the paid input.
    # Check exact rounded results, including the last finite midpoint, with
    # an oracle independent of both the report rows and the library sums.
    top = float.fromhex("0x1.fffffffffffffp1023")
    q = 2.0 ** 969
    count = 0
    for big, rest, tail in ((2**53, [1, 1], 2), (2**60, [100]*64, 2),
                            (top, [q, 0, 0], 1), (top, [q, q, 0], 1),
                            (top, [q, q, q], 1)):
        for pos in (0, len(rest)//2, len(rest)):
            values = rest[:pos] + [big] + rest[pos:]
            req = dict(triangle=[[0]*(len(rest)-i) + [v] for i, v in enumerate(values)],
                       factors=[1]*len(rest), tail=tail)
            result = subprocess.run(["moon", "run", "cmd/moonrunoff", "--target", target,
                                     "--", "--request", json.dumps(req, separators=(",", ":"))],
                                    cwd=ROOT, capture_output=True, text=True, timeout=90)
            count += 1
            try:
                expected = math.fsum(values)
            except OverflowError:
                require(result.returncode == 2 and (result.stdout + result.stderr).startswith("Numerical"),
                        ("missed overflow", pos, result.returncode))
                continue
            require(result.returncode == 0, ("unexpected CLI error", pos, result.stderr))
            got = json.loads(result.stdout)
            for field, multiplier in (("latest", 1), ("reserve", tail-1), ("ultimate", tail)):
                require(float(got["total_" + field]) == expected * multiplier,
                        ("rounded sum mismatch", field, pos))
            require(math.fsum(x["amount"] for x in got["payments"]) == expected * (tail-1),
                    ("unbalanced payment stream", pos))
    return count


def check_prefixes_and_exposure(target):
    count = 0

    def invoke(req, overflow=False):
        nonlocal count
        count += 1
        result = subprocess.run(["moon", "run", "cmd/moonrunoff", "--target", target,
                                 "--", "--request", json.dumps(req, separators=(",", ":"))],
                                cwd=ROOT, capture_output=True, text=True, timeout=90)
        if overflow:
            require(result.returncode == 2 and (result.stdout + result.stderr).startswith("Numerical"),
                    "missed prefix overflow")
            return
        require(result.returncode == 0, ("unexpected CLI error", req, result.stderr))
        return json.loads(result.stdout)

    b = 4 * 10**16
    for suffix in ([5, 13, 6], [10, 3, 11]):
        row = [b] + suffix
        for average in ("volume", "simple", "regression"):
            for extra in ({}, dict(estimator="bornhuetter-ferguson", prior=[0, 0, 0, b]),
                          dict(estimator="benktander", prior=[0, 0, 0, b]),
                          dict(estimator="cape-cod", exposure=[b, 1, 1, b])):
                got = invoke(dict(incremental=True, triangle=[row, [0]*3, [0]*2, [b]],
                                  average=average, **extra))
                require(float(got["origins"][0]["latest"]) == math.fsum(row), "incorrect prefix")
                require(math.isclose(got["total_reserve"], sum(suffix), rel_tol=1e-14),
                        ("incorrect fitted reserve", got["total_reserve"]))
    q = 2.7442804256102397e292
    invoke(dict(incremental=True, factors=[1, 1],
                triangle=[[1.7976931348623153e308, q, q], [0, 0], [0]]), overflow=True)
    u = Q(1, 2**1074)
    paid = 1e-300
    for factor in (2.0**53, 1e300, 3.0):
        for k in (1, 5):
            exposure = k*u/2 + u/(2*Q(factor))
            audit = invoke(dict(triangle=[[0, 0], [paid]], estimator="cape-cod", audit=True,
                                tail=2, factors=[factor], exposure=[float(k*u), float(u)]))["audit"]
            require(audit["adjusted_exposure"] == float(exposure), "exposure double rounding")
            require(float(audit["rate"]) == float(Q(paid)/exposure), "rounded rate denominator")
    return count


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--target", choices=("wasm-gc", "wasm", "js", "native"), default="wasm-gc")
    args = parser.parse_args()
    count = comparisons = 0
    for request in cases():
        result = subprocess.run(["moon", "run", "cmd/moonrunoff", "--target", args.target,
                                 "--", "--request", json.dumps(request, separators=(",", ":"))],
                                cwd=ROOT, capture_output=True, text=True, timeout=90)
        require(result.returncode == 0, ("CLI failed", count, result.stderr))
        got = json.loads(result.stdout)
        comparisons += verify(request, got)
        count += 1
    print(json.dumps(dict(cases=count, payment_comparisons=comparisons,
                         aggregate_cases=check_aggregation(args.target),
                         prefix_exposure_cases=check_prefixes_and_exposure(args.target), target=args.target, seed=SEED)))


if __name__ == "__main__":
    main()
