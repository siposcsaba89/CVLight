"""Compiles the kernels to SPIR-V. Run it after each change of a kernel and commit the results.

usage: compile_kernels.py <folder with clspv and spirv-val>
"""
import hashlib
import pathlib
import re
import subprocess
import sys

OPTIONS = ["--spv-version=1.3", "--use-native-builtins=pow", "--cl-kernel-arg-info"]


def read(path):
    return path.read_bytes().replace(b"\r\n", b"\n")


def main():
    tools = pathlib.Path(sys.argv[1])
    kernels = pathlib.Path(__file__).resolve().parent.parent / "src" / "kernels"
    output = kernels / "spirv"
    output.mkdir(exist_ok=True)
    hashes = []
    for source in sorted(kernels.glob("*.cl")):
        binary = output / (source.stem + ".spv")
        subprocess.run([tools / "clspv", *OPTIONS, source, "-o", binary], check=True)
        subprocess.run([tools / "spirv-val", "--target-env", "vulkan1.2", binary], check=True)
        text = read(source)
        for header in re.findall(rb'^#include "(.+)"', text, re.MULTILINE):
            text += read(kernels / header.decode())
        hashes.append(f"{hashlib.sha256(text).hexdigest()} {source.stem}\n")
    (output / "sources.sha256").write_text("".join(hashes), newline="\n")


if __name__ == "__main__":
    main()
