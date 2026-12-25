"""Exercise user argument boundaries on the actual selected runner."""
import argparse
import json
from pathlib import Path
import subprocess


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--target", default="wasm-gc", choices=("wasm-gc", "wasm", "js", "native"))
    target = parser.parse_args().target
    cmd = ["moon", "run", "cmd/moonrunoff", "--target", target, "--"]

    def run(*args):
        return subprocess.run(cmd + list(args), cwd=Path(__file__).resolve().parents[1],
                              capture_output=True, text=True, timeout=90)

    def reject(kind, *args):
        result = run(*args)
        # On RC1–RC3, eprintln falls back to stdout only on wasm-gc.
        message, other = result.stderr, result.stdout
        if target == "wasm-gc":
            message, other = other, message
        if (result.returncode != 2 or other.strip() or not message.startswith(kind)
                or len(message.splitlines()) != 1):
            raise AssertionError((args, result.returncode, result.stdout, result.stderr))

    payload = json.dumps({"triangle": [[10, 20], [10]]})
    for args in [(), ("--request",), ("--bogus", "--request", payload),
                 ("--request", payload, "--bogus"), ("--request", "--request", payload),
                 ("--estimator", "bornhuetter-ferguson", "--prior", "[0,4]", "--request", payload)]:
        reject("Usage:", *args)
    reject("Parse", "--request", "{}")
    reject("Numerical", "--request", '{"triangle":[[1,2],[1e-310]],"factors":[1.0000000000000002]}')
    for model, expected in [("chain-ladder", 10), ("bornhuetter-ferguson", 2)]:
        request = json.loads(payload)
        if model != "chain-ladder":
            request.update(estimator=model, prior=[0, 4])
        result = run("--request", json.dumps(request))
        result.check_returncode()
        report = json.loads(result.stdout)
        if report["estimator"] != model or report["total_reserve"] != expected:
            raise AssertionError(report)
    print(target, "CLI: 6 invalid invocations and 2 request errors rejected without panic, both valid model results verified")


if __name__ == "__main__":
    main()
