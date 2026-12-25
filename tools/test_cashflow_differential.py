"""Self-check the independent oracle and its failure detection under -O too."""
import copy
import unittest
from cashflow_differential import reference, require, verify


class CashflowOracleTests(unittest.TestCase):
    def setUp(self):
        self.request = {"triangle": [[100, 150, 180], [120, 180], [140]],
                        "factors": [1.5, 1.2]}
        ultimate, payments = reference(self.request)
        rows = [{"origin": i, "age": 2 - i, "latest": self.request["triangle"][i][-1],
                 "ultimate": float(u), "reserve": float(u) - self.request["triangle"][i][-1]}
                for i, u in enumerate(ultimate)]
        self.got = {"schema": "moonrunoff/v1", "origins": rows,
                    "total_reserve": sum(row["reserve"] for row in rows),
                    "payments": [{"origin": i, "age": age, "calendar": i + age,
                                  "is_tail": tail, "amount": float(amount)}
                                 for (i, age, tail), amount in payments.items()]}

    def test_hand_computed_expected(self):
        self.assertAlmostEqual(self.got["total_reserve"], 148)
        self.assertEqual(verify(self.request, self.got), 3)

    def test_cancellation_cannot_hide_a_missing_reserve(self):
        req = dict(triangle=[[1, 2], [10**16]], estimator="bornhuetter-ferguson", prior=[0, 2])
        got = dict(schema="moonrunoff/v1", total_reserve=1, origins=[
            dict(origin=0, age=1, latest=2, ultimate=2, reserve=0),
            dict(origin=1, age=0, latest=10**16, ultimate=10**16, reserve=1)],
            payments=[dict(origin=1, age=1, calendar=2, is_tail=False, amount=1)])
        verify(req, got)
        got["origins"][1]["reserve"] = got["payments"][0]["amount"] = got["total_reserve"] = 0
        with self.assertRaises(AssertionError):
            verify(req, got)

    def test_explicit_require_survives_optimization(self):
        with self.assertRaises(AssertionError):
            require(False, "must not be disabled")

    def test_negative_nonfinite_duplicate_and_geometry_rejected(self):
        for field, value in (("amount", -1), ("amount", float("nan")), ("calendar", 99)):
            bad = copy.deepcopy(self.got)
            bad["payments"][0][field] = value
            with self.assertRaises(AssertionError):
                verify(self.request, bad)
        bad = copy.deepcopy(self.got)
        bad["payments"].append(bad["payments"][0])
        with self.assertRaises(AssertionError):
            verify(self.request, bad)

    def test_budget_and_ultimate_mismatch_rejected(self):
        for field in ("reserve", "ultimate"):
            bad = copy.deepcopy(self.got)
            bad["origins"][2][field] += 1
            with self.assertRaises(AssertionError):
                verify(self.request, bad)

    def test_zero_weight_payment_cannot_receive_drift(self):
        req = {"triangle": [[1, 1, 1], [1, 1], [1]], "factors": [2, 1]}
        got = {"schema": "moonrunoff/v1", "origins": [], "payments": []}
        ultimate, payments = reference(req)
        got["origins"] = [{"origin": i, "age": 2-i, "latest": 1,
                           "ultimate": float(u), "reserve": float(u)-1}
                          for i, u in enumerate(ultimate)]
        got["total_reserve"] = 1
        got["payments"] = [{"origin": i, "age": age, "calendar": i+age,
                            "is_tail": tail, "amount": float(amount)}
                           for (i, age, tail), amount in payments.items()]
        verify(req, got)
        got["payments"][-1]["amount"] = 1e-17
        with self.assertRaises(AssertionError):
            verify(req, got)


if __name__ == "__main__":
    unittest.main()
