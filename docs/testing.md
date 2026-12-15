# Testing

This document describes the testing strategy, framework, and practices
for the linux-setup-script repository.

## Overview

The repository has a dependency-free POSIX `sh` unit test suite under
`tests/`. It needs no framework installation (no Bats): plain `sh`
(or `dash`) plus core utilities and, optionally, `jq` for the JSON
config tests. Tests run unprivileged — they never invoke `sudo`/`su`
and never touch real system paths.

Static checks complement the suite: ShellCheck (`bash` workflow) and
POSIX syntax checks (`sh -n`, also part of the `bash` workflow
history; run locally as shown below).

## Test Structure

```
tests/
├── run-tests.sh            # runs every test-*.sh, one process each
├── helpers/
│   └── test-helper.sh      # assertion helpers and runner
├── test-common.sh          # scripts/common/common.sh, apps.sh
├── test-config.sh          # scripts/common/config.sh
├── test-filesystem.sh      # scripts/common/filesystem.sh
├── test-package-management.sh
├── test-permissions.sh     # scripts/common/permissions.sh
└── test-system-info.sh     # scripts/common/system-info.sh
```

Each test file is executed in its own shell process by
`tests/run-tests.sh`, so sourcing a module under test cannot leak
state into other files. Within a file, each test runs in a subshell
with a fresh temporary directory exported as `${TEST_TEMP_DIR}`.

## Running Tests

```bash
# Whole suite
sh tests/run-tests.sh

# POSIX-strict shell
dash tests/run-tests.sh

# A single file
sh tests/test-config.sh
```

The exit status is non-zero if any test file fails. JSON tests skip
themselves when `jq` is absent; all other tests run anywhere.

CI runs the suite under both `sh` and `dash`
(`.github/workflows/test.yml`) on every push and pull request to
`master`. ShellCheck runs in `.github/workflows/bash.yml`.

## Writing Tests

Source the helper, define `test_*` functions, then register them:

```sh
#!/bin/sh
set -u

. "${TESTS_DIR}/helpers/test-helper.sh"
. "${REPO_DIR:-.}/scripts/common/filesystem.sh"

test_create_directory() {
    create_directory "${TEST_TEMP_DIR}/nested/dir"
    assert_dir_exists "${TEST_TEMP_DIR}/nested/dir" "nested directory created"
}

test_begin
run_test "create_directory" test_create_directory
test_end
```

Assertion helpers (each takes a message as its first argument):

| Helper | Purpose |
|--------|---------|
| `assert_equals EXPECTED ACTUAL MESSAGE` | string equality |
| `assert_true MESSAGE COMMAND...` | command succeeds |
| `assert_false MESSAGE COMMAND...` | command fails |
| `assert_file_exists PATH MESSAGE` | regular file exists |
| `assert_dir_exists PATH MESSAGE` | directory exists |
| `assert_file_absent PATH MESSAGE` | path does not exist |
| `assert_file_contains PATH SUBSTRING MESSAGE` | fixed-string match |

Failures are recorded per test, so a failing assertion fails its
test even if a later assertion in the same function succeeds.

## Isolation Rules

Tests must stay hermetic:

- **Never escalate privileges.** `run_as_su` is redefined in test
  files to execute directly, so no `sudo`/`su` prompt can occur.
  The one test of the real `run_as_su` runs with privileges disabled
  and asserts it refuses *before* reaching `sudo`.
- **Stub system binaries via `PATH`.** `pacman`, `apt-cache`,
  `flatpak`, `codium`, `cargo`, `dumpsys`, `uname`, and `lscpu` are
  replaced by argument-recording stubs in a temporary bin directory
  prepended to `PATH` (see `test-package-management.sh`,
  `test-permissions.sh`, `test-system-info.sh`).
- **Stub system paths via variables.** Detection code reads
  `${ROOT_ETC}`, `${ROOT_PROC}`, `${ROOT_VAR_LIB}`, and friends from
  `filesystem.sh`; tests point them at temporary directories.
- **Pre-set detection guards.** `system-info.sh` skips its
  source-time detection when `DISTRO_FAMILY` is already set, which
  `test-package-management.sh` uses to source `package-management.sh`
  without probing the host. Tests that *do* exercise detection stub
  `uname`/`lscpu` and `${ROOT_ETC}/os-release` first.
- **Use temporary directories only.** All file mutations happen
  under `${TEST_TEMP_DIR}` or a stub root created with `mktemp -d`.

## What Is Covered

| Module | Coverage |
|--------|----------|
| `filesystem.sh` | existence probes, `does_bin_exist`, create file/dir/symlink, read/append, checksums, update-if-distinct, remove, `REPO_DIR` resolution |
| `common.sh` | `get_preferred_script_shell`, `run_as_su` refusal, `run_script` |
| `apps.sh` | Firefox/LibreWolf profile-dir precedence and parsing |
| `config.sh` | `is_value_string`, INI get/set (update, append, quoting, sections, idempotency), pair setting, JSON properties, launcher entry bounds/editing/creation |
| `system-info.sh` | distro detection from `os-release`, arch mapping, CPU vendor/model parsing, screen/display fallbacks, locale parsing, uptime formatting, Optimus and immutability predicates |
| `package-management.sh` | installed/required probes for Arch and Debian families, Flatpak (incl. branch), VS Code extensions, Cargo, GitHub packages, Steam apps, webapps, OS dispatch |
| `permissions.sh` | Flatpak metadata parsing, permission show/set conversions (incl. location mapping), shared-object get/set, Android permission parsing |

Not covered (by design): the top-level `scripts/configure-*.sh`,
`install-packages.sh`, and `clean-files.sh` orchestrators, which
mutate a live system and are exercised only by running `run.sh` on a
disposable machine or container. GSettings, PulseAudio, modprobe,
and XML (`xmlstarlet`) paths in `config.sh`/`permissions.sh` are
likewise untested; add stub binaries in the style above when those
paths change.

## Static Checks

```bash
# POSIX syntax for every script
find . -name '*.sh' -not -path './.git/*' -exec sh -n {} +

# ShellCheck at error severity (as in CI)
find . -name '*.sh' -not -path './.git/*' -print0 \
  | xargs -0 shellcheck --shell=sh --severity=error
```
