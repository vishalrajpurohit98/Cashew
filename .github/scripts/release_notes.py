"""Writes the notes for a release from the commit messages since the
previous release (the newest build-* tag), as Markdown between
<!-- notes --> markers. The app shows that part in its "Update available"
popup (lib/struct/updateCheck.dart).

Usage: python3 release_notes.py OUTPUT_FILE
"""
import subprocess
import sys


def git(*args):
    return subprocess.run(["git", *args], capture_output=True, text=True).stdout


def notes_from_log(log):
    """log: commits as "subject\\nbody" separated by \\x1e"""
    lines = []
    for commit in log.split("\x1e"):
        commit = commit.strip("\n")
        if not commit.strip():
            continue
        subject, _, body = commit.partition("\n")
        lines.append("- **" + subject.strip() + "**")
        for line in body.splitlines():
            text = line.strip()
            if not text or text.startswith(("Co-Authored-By:", "Claude-Session:")):
                continue
            if text.startswith("- "):
                lines.append("  " + text)
            elif lines and lines[-1].startswith("  - "):
                # continuation of the previous bullet
                lines[-1] += " " + text
            else:
                lines.append("  - " + text)
    return lines


def main():
    out = sys.argv[1]
    tags = git("tag", "--list", "build-*", "--sort=-creatordate").split()
    rev_range = [tags[0] + "..HEAD"] if tags else ["-1"]
    log = git("log", "--no-merges", "--format=%s%n%b%x1e", *rev_range)
    lines = notes_from_log(log) or ["- Rebuilt with no new changes"]
    with open(out, "w") as f:
        f.write("## What's new\n\n<!-- notes -->\n")
        f.write("\n".join(lines) + "\n")
        f.write("<!-- /notes -->\n")


if __name__ == "__main__":
    main()
