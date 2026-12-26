# A minimal container for building and testing parseSEG

This folder holds a small, self-contained build environment: what CI needs to run the test suite
on Linux, and no more. CI builds it and runs the suite in it; to use it yourself, put it where you
need it.

- `Dockerfile`: Ubuntu 24.04, gcc and clang, and Nim 2.4.4 (the version CI uses) with atlas
  and nimble. On x86-64 it also includes nph 0.7.0 for `nim fmt` and the format check.
  The image takes Nim from nim-lang.org, and from the Nim project's build archive on GitHub
  when that does not answer or answers with another file.
  The test suite needs no other system packages.
- `devcontainer.json`: opens the repository in that container (VS Code, Cursor, or any editor
  that reads devcontainer files) and fetches the dependencies.

## With an editor that supports dev containers

1. Remove any existing `.devcontainer/` at the repository root. Copy this folder there with
   `cp -r contrib/devcontainer .devcontainer`.
2. Open the repository and choose "Reopen in Container"; the dependencies are fetched once it
   starts.

## With Docker alone

Run the same commands on Linux, macOS, and Windows PowerShell. Run the last two commands inside
the container.

```
docker build -t parseseg-dev contrib/devcontainer
docker run --rm -it -v "${PWD}:/src" -w /src parseseg-dev bash
atlas rep atlas.lock
nim test
```

On Linux, if your UID or GID differs from 1000, add
`--build-arg USER_UID=$(id -u) --build-arg USER_GID=$(id -g)` to `docker build` so the container
can write to the mounted clone. The arm64 build for Apple silicon is untested.

## Inside the container

    nim test                    # the test suite
    nim testRelease             # the suite in -d:release and -d:danger builds
    nim asan                    # under AddressSanitizer
    nim testV3                  # the release build the command line tool ships (x86-64-v3, AVX2)
    nim cli                     # the command line tool: bin/parseSEG
    nim docs                    # the HTML documentation

Another Nim version needs more than `--build-arg NIM_VERSION=...`, because the checksums are for one
version: also give `NIM_SHA256_LINUX_X64` (`NIM_SHA256_LINUX_ARM64` on arm64) and, for the download
from GitHub, `NIM_NIGHTLY`. The `Dockerfile` says where to find them.

Not included: zig (the `zig*` build tasks and `nim winCross` need it).
