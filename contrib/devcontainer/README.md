# A minimal container for building and testing parseSEG

This folder holds a small, self-contained build environment: what CI needs to run the test suite
on Linux, and no more. CI builds it and runs the suite in it; to use it yourself, put it where you
need it.

- `Dockerfile`: Ubuntu 24.04, gcc and clang, and Nim 2.4.0 (the version CI uses) with atlas,
  nimble and nimpretty. The test suite needs no other system packages.
- `devcontainer.json`: opens the repository in that container (VS Code, Cursor, or any editor
  that reads devcontainer files) and fetches the dependencies.

## With an editor that supports dev containers

1. Copy this folder to `.devcontainer/` at the repository's root:
   `cp -r contrib/devcontainer .devcontainer`
2. Open the repository and choose "Reopen in Container"; the dependencies are fetched once it
   starts.

## With Docker alone

    docker build -t parseseg-dev contrib/devcontainer
    docker run --rm -it -v "$PWD":/src -w /src parseseg-dev bash
    atlas rep atlas.lock        # the dependencies, at the commits atlas.lock names

## Inside the container

    nim test                    # the test suite
    nim testRelease             # the suite in -d:release and -d:danger builds
    nim asan                    # under AddressSanitizer
    nim testV3                  # the release build the command line tool ships (x86-64-v3, AVX2)
    nim cli                     # the command line tool: bin/parseSEG
    nim docs                    # the HTML documentation

Another Nim version: `docker build --build-arg NIM_VERSION=2.4.2 ...`. Not included: zig (the
`zig*` build tasks and `nim winCross` need it).
