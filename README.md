# FlowCode and FloworkOS

This workspace contains two related projects:

- **[FlowCode](./FlowCode/README.md)** is the primary project: a programming
  language and toolchain being developed for building applications and
  FloworkOS.
- **FloworkOS** (`./floworkos/`) is an independent Linux-based operating system
  project that uses FlowCode as its main language for its own userland and
  system components.

## Project principles

- When FloworkOS needs a language feature that FlowCode does not have yet,
  improve FlowCode and add tests rather than moving core logic to Rust or
  another language.
- Use the upstream Linux kernel as FloworkOS's kernel base.
- Do not depend on X.Org. The long-term target is a FlowCode-built display
  server/compositor compatible with X11; the early GUI prototype uses Linux
  DRM/KMS directly. See the [roadmap](./roadmap.md).
- Use Slint for the GUI while keeping native adapters small and application
  logic in FlowCode wherever practical.

## Current status

FloworkOS boots Linux in QEMU, runs a FlowCode serial console, and has a
persistent ext4 image. A Slint prototype renders through Bochs DRM at 1280x800.
Synthetic Slint pointer and Escape events reach the FlowCode worker in the host
smoke test. QEMU verifies both the default 1280x800 render and an alternate
1024x768 boot mode; live mode switching and actual guest USB input still need
verification. Missing DRM is tested separately: the app reports the failure
and the guest returns to the FlowCode console. The
[roadmap](./roadmap.md) tracks milestones, prerequisites, and test commands.

## Getting started

For FlowCode usage and its complete toolchain documentation, start with the
[FlowCode README](./FlowCode/README.md). A basic version check from this
workspace is:

```sh
cd FlowCode
./bin/flow version
```

Build and test the FloworkOS baseline from its project directory:

```sh
cd floworkos
./scripts/build-and-test.sh
```

The Slint prototype requires the dependencies and SDK version listed in the
[roadmap](./roadmap.md). Its build includes the synthetic input smoke test; the
QEMU tests verify default/alternate resolution rendering, USB device
enumeration, and fallback when DRM is unavailable; they do not verify guest
input delivery or live mode switching:

```sh
cd floworkos
./scripts/build-slint-prototype.sh
python3 ./scripts/test-slint-kms.py
```

## License

Original project code and documentation are licensed under the MIT License;
see [LICENSE](./LICENSE). Third-party components retain their own licenses and
notices. In particular, the Linux kernel source and other bundled dependencies
are not relicensed by this workspace's MIT license.
