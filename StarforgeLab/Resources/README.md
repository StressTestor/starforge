# optional Mac runtime

A local development build can use Python from the checkout. For a bundle that can export after leaving the checkout, prepare the private runtime first.

```sh
./scripts/vendor_python.sh
./script/build_and_run.sh --verify
```

The first command downloads BeeWare Python-Apple-support 3.12-b9 and pinned CPython wheels for the build Mac. It compiles the launcher, refreshes the generated directories here and checks imports. It requires network access, Python with pip and the Apple build tools.

The second command uses existing resources. It stages the current `starforge/` source and `libStarforgeMetal.dylib` together on every build. A stale `engine/` directory here has no effect.

`Python.xcframework/`, `bin/python3`, `pysite/`, `wheels/` and `BUILDINFO` are generated locally and ignored by Git. These files contain architecture-specific dependencies. FFmpeg is separate.
