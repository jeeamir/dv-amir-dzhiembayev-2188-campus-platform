"""CI gate: the variant's password policy must reject weak passwords and accept strong ones."""

import os
import sys

from app.security import check_password

MIN_LENGTH = int(os.environ.get("PASSWORD_MIN_LENGTH") or 15)
REQUIRE_SYMBOL = (os.environ.get("PASSWORD_REQUIRE_SYMBOL") or "true").lower() in ("true", "1", "yes")

# (password, expected ok, reason) - test examples, not real secrets
CASES = [
    ("Beshbarmak#202", False, "14 chars, shorter than the minimum"),
    ("Beshbarmak20260", False, "no symbol"),
    ("password", False, "common password"),
    ("Beshbarmak#2026", True, "meets the policy"),
]


def main() -> int:
    print(f"policy: min_length={MIN_LENGTH} require_symbol={REQUIRE_SYMBOL}")
    failed = 0
    for password, expected, reason in CASES:
        ok = check_password(password, min_length=MIN_LENGTH, require_symbol=REQUIRE_SYMBOL)["ok"]
        if ok == expected:
            print(f"PASS  expected ok={expected} ({reason})")
        else:
            print(f"FAIL  expected ok={expected}, got ok={ok} ({reason})")
            failed += 1
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
