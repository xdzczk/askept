#!/usr/bin/env python3
"""Round-trip a passphrase file with this repository and the age command.

The code in this file is under the Unlicense, with the rest of the repository.
"""

import os
import pathlib
import pty
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
PACKAGE = ROOT / "Packages" / "AsKeptKit"


def run_pty(argv, responses):
    pid, fd = pty.fork()
    if pid == 0:
        os.execvp(argv[0], argv)
    pending = list(responses)
    buffer = b""
    while True:
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            break
        if not chunk:
            break
        buffer += chunk
        if pending and b"passphrase" in buffer.lower():
            os.write(fd, (pending.pop(0) + "\n").encode())
            buffer = b""
    _, status = os.waitpid(pid, 0)
    code = os.waitstatus_to_exitcode(status)
    if code != 0:
        sys.exit(f"command failed ({code}): {' '.join(argv)}")


def main():
    if shutil.which("age") is None:
        print("age is not installed", file=sys.stderr)
        return 1
    build = ["swift", "build", "-c", "release", "--package-path", str(PACKAGE)]
    if scratch := os.environ.get("ASKEPT_SWIFT_SCRATCH"):
        build.extend(["--scratch-path", scratch])
    subprocess.check_call(build + ["--product", "askept-age"])
    bin_dir = subprocess.check_output(build + ["--show-bin-path"], text=True).strip()
    tool = str(pathlib.Path(bin_dir) / "askept-age")
    phrase = "correct horse"
    with tempfile.TemporaryDirectory(prefix="askept-age-interop-") as name:
        work = pathlib.Path(name)
        plain = work / "plain.bin"
        plain.write_bytes(bytes(range(256)) * 512 + b"the boiler manual")
        ours = work / "ours.age"
        subprocess.run([tool, "encrypt", "18", str(plain), str(ours)], input=phrase + "\n", text=True, check=True)
        opened = work / "opened.bin"
        run_pty(["age", "-d", "-o", str(opened), str(ours)], [phrase])
        if opened.read_bytes() != plain.read_bytes():
            print("age did not decrypt the file this repository wrote", file=sys.stderr)
            return 1
        theirs = work / "theirs.age"
        run_pty(["age", "-p", "-o", str(theirs), str(plain)], [phrase, phrase])
        back = work / "back.bin"
        subprocess.run([tool, "decrypt", "-", str(theirs), str(back)], input=phrase + "\n", text=True, check=True)
        if back.read_bytes() != plain.read_bytes():
            print("this repository did not decrypt the file age wrote", file=sys.stderr)
            return 1
    print("age-interop-ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
