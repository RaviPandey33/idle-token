import json
import sys
import time
from providers import CACHE, collect, write_json


def main():
    now = time.time()
    try:
        data = collect(json.load(sys.stdin), now)
        write_json(CACHE, data)
        print(
            "Idle Token · "
            + " · ".join(f"{d // 60}h {left}% left" for d, left, _ in data["windows"])
        )
    except (ValueError, TypeError, KeyError, AttributeError):
        write_json(CACHE, {"at": 0, "windows": []})
        print("Idle Token · waiting for both limits")


if __name__ == "__main__":
    main()
