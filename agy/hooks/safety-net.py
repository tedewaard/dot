#!/usr/bin/env python3
"""Antigravity PreToolUse hook: block destructive shell commands (cc-safety-net style)."""

from __future__ import annotations

import json
import re
import shlex
import sys


SHELL_PROGS = {"sh", "bash", "zsh", "dash", "ksh"}
DOWNLOAD_PROGS = {"curl", "wget"}
DANGEROUS_RM_TARGETS = {"/", "/*", "~", "~/*", "$HOME", "${HOME}", ".", "..", "./", "../"}


def deny(reason: str) -> None:
    print(json.dumps({"decision": "deny", "reason": reason}))
    sys.exit(0)


def split_unquoted(text: str, seps: tuple[str, ...]) -> list[str]:
    """Split shell text on top-level unquoted separators."""
    parts: list[str] = []
    buf: list[str] = []
    in_single = False
    in_double = False
    escaped = False
    i = 0
    n = len(text)
    ordered_seps = sorted(seps, key=len, reverse=True)

    while i < n:
        ch = text[i]
        if escaped:
            buf.append(ch)
            escaped = False
            i += 1
            continue
        if ch == "\\" and not in_single:
            buf.append(ch)
            escaped = True
            i += 1
            continue
        if ch == "'" and not in_double:
            in_single = not in_single
            buf.append(ch)
            i += 1
            continue
        if ch == '"' and not in_single:
            in_double = not in_double
            buf.append(ch)
            i += 1
            continue
        if not in_single and not in_double:
            matched = None
            for sep in ordered_seps:
                if text.startswith(sep, i):
                    matched = sep
                    break
            if matched is not None:
                parts.append("".join(buf).strip())
                buf = []
                i += len(matched)
                continue
        buf.append(ch)
        i += 1

    if buf:
        parts.append("".join(buf).strip())
    return [p for p in parts if p]


def split_segments(cmd: str) -> list[str]:
    return split_unquoted(cmd, ("&&", "||", ";", "\n"))


def strip_prefixes(tokens: list[str]) -> list[str]:
    """Strip leading env assignments and wrapper commands (sudo, env, command)."""
    i = 0
    while i < len(tokens):
        tok = tokens[i]
        if re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", tok):
            i += 1
            continue
        if tok in ("sudo", "command", "env", "nohup"):
            i += 1
            # Skip short flags for sudo/env (e.g., sudo -u root)
            while i < len(tokens) and tokens[i].startswith("-"):
                i += 1
            continue
        break
    return tokens[i:]


def check_git(args: list[str]) -> str | None:
    """Check git subcommands for destructive operations."""
    # Skip global git flags like -C <dir>, --git-dir=..., -c k=v
    i = 0
    while i < len(args) and args[i].startswith("-"):
        flag = args[i]
        i += 1
        if flag in ("-C", "-c", "--git-dir", "--work-tree", "--namespace") and i < len(args):
            i += 1
    if i >= len(args):
        return None

    subcmd = args[i]
    rest = args[i + 1 :]

    if subcmd == "reset" and "--hard" in rest:
        return "Blocked 'git reset --hard' (discards uncommitted work). Ask the user first."

    if subcmd == "clean":
        has_force = any(
            t == "--force" or (t.startswith("-") and not t.startswith("--") and "f" in t[1:])
            for t in rest
        )
        has_dry_run = any(
            t == "--dry-run" or (t.startswith("-") and not t.startswith("--") and "n" in t[1:])
            for t in rest
        )
        if has_force and not has_dry_run:
            return "Blocked 'git clean -f' (permanently deletes untracked files). Use '-n' to preview or ask the user."

    if subcmd == "push":
        has_force = any(
            t == "--force" or (t.startswith("-") and not t.startswith("--") and "f" in t[1:])
            for t in rest
        )
        has_lease = any(t.startswith("--force-with-lease") for t in rest)
        if has_force and not has_lease:
            return "Blocked force push ('git push --force' / '-f'). Use '--force-with-lease' or ask the user."

    if subcmd == "branch":
        if any(t == "-D" or (t.startswith("-") and not t.startswith("--") and "D" in t[1:]) for t in rest):
            return "Blocked 'git branch -D' (force-deletes an unmerged branch). Use '-d' or ask the user."

    if subcmd in ("checkout", "restore"):
        non_flags = [t for t in rest if not t.startswith("-")]
        if "." in non_flags:
            return f"Blocked 'git {subcmd}' targeting '.' (discards all working-tree changes). Ask the user or target specific files."

    return None


def check_rm(args: list[str]) -> str | None:
    """Block recursive rm targeting root, home, or current/parent directory."""
    recursive = False
    targets: list[str] = []
    after_double_dash = False

    for tok in args:
        if not after_double_dash and tok == "--":
            after_double_dash = True
            continue
        if not after_double_dash and tok.startswith("-"):
            if tok in ("--recursive",) or (not tok.startswith("--") and ("r" in tok[1:] or "R" in tok[1:])):
                recursive = True
            continue
        targets.append(tok)

    if not recursive:
        return None

    for target in targets:
        normalized = target.rstrip("/") or "/"
        if target in DANGEROUS_RM_TARGETS or normalized in ("/", "~", "$HOME", "${HOME}", ".", ".."):
            return f"Blocked recursive rm targeting '{target}'. Ask the user before running."

    return None


def check_command(cmd: str) -> str | None:
    for segment in split_segments(cmd):
        pipe_parts = split_unquoted(segment, ("|",))
        saw_downloader = False

        for part in pipe_parts:
            try:
                tokens = shlex.split(part)
            except ValueError:
                tokens = part.split()
            tokens = strip_prefixes(tokens)
            if not tokens:
                continue

            prog = tokens[0].rsplit("/", 1)[-1]
            args = tokens[1:]

            if saw_downloader and prog in SHELL_PROGS:
                return "Blocked piping a downloaded script directly into a shell. Download and inspect it first."
            if prog in DOWNLOAD_PROGS:
                saw_downloader = True

            if prog == "git":
                reason = check_git(args)
                if reason:
                    return reason
            elif prog == "rm":
                reason = check_rm(args)
                if reason:
                    return reason

    return None


def main() -> None:
    try:
        payload = json.load(sys.stdin)
    except Exception:
        print("{}")
        return

    tool_call = payload.get("toolCall") or {}
    args = tool_call.get("args") or {}
    cmd = args.get("CommandLine") or ""
    if not isinstance(cmd, str) or not cmd.strip():
        print("{}")
        return

    reason = check_command(cmd)
    if reason:
        deny(reason)

    print("{}")


if __name__ == "__main__":
    main()
