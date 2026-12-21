#!/usr/bin/env python3
"""Antigravity SessionStart hook: inject `bd prime` context when BEADS_DIR is set."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys


def main() -> None:
    try:
        sys.stdin.read()
    except Exception:
        pass

    beads_dir = os.environ.get("BEADS_DIR", "").strip()
    if not beads_dir or not shutil.which("bd"):
        print("{}")
        return

    try:
        proc = subprocess.run(
            ["bd", "prime"],
            capture_output=True,
            text=True,
            timeout=8,
            check=False,
        )
    except Exception:
        print("{}")
        return

    output = proc.stdout.strip()
    if proc.returncode != 0 or not output:
        print("{}")
        return

    print(
        json.dumps(
            {
                "injectSteps": [
                    {
                        "systemMessage": {
                            "systemMessage": output,
                        }
                    }
                ]
            }
        )
    )


if __name__ == "__main__":
    main()
