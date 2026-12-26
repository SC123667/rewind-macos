# Stage one hunk

Run from a reviewed checkout on macOS with the relevant runtime available.

    ./build.sh
    ./examples/run.sh selective-staging

A real disposable Git repository keeps the previously staged hunk in the same file. An overlapping change leaves the index byte-identical.

[All examples](../README.md) · [Implementation](../run.sh)
