# Project instructions

## What this repository does

This repository contains GitHub Actions workflows and customization scripts for building OpenWrt/Lean's LEDE firmware for HC5661, HC5661A, Newifi D2, and RE-SP-01B. It does not contain the OpenWrt source tree; workflows clone that source and apply this repository's changes there.

## Where changes belong

- `.github/workflows/` defines build, package-size test, and source-update workflows. Preserve workflow inputs, job outputs, environment-variable handoffs, and artifact naming when changing a workflow.
- `device-env.sh` maps numeric device choices to source repositories/branches, the matching `diy-part2` script, and a `testSeq` file. Keep those values consistent with the workflow inputs and target definitions in the selected scripts.
- `diy-part1.sh` runs in the cloned OpenWrt source tree before feed updates. Device-specific `diy-part2` scripts run there after feed installation and generate `.config`; they source the matching `Configurator-*-32M.sh` for package configuration.
- `testSeq/*.ini` files are ordered package-configuration test sequences consumed by `[AIO]SizeTest.yml`. Preserve their existing Kconfig line syntax, `@` test-heading lines, `#` disabled-option lines, and required final blank line.
- `cgi/` contains scripts copied into the built image's `www/cgi-bin`. Keep the CGI wrapper's response headers and JSON output compatible with its shell helper.

## Making changes

- Keep changes scoped to the requested device, source family (OpenWrt or Lean's LEDE), workflow, or package tier. Similar scripts may intentionally differ between source families; compare their corresponding variants before sharing or copying behavior.
- Build scripts rely on their working directory being the OpenWrt source root. Preserve this assumption and existing relative-path behavior; resolve paths through the script directory only where the existing script does so.
- Configuration scripts append OpenWrt Kconfig entries to `.config`; retain valid `CONFIG_*` and `# CONFIG_* is not set` syntax. Do not treat the `.ini` test sequences as conventional INI key/value files.
- Workflows download upstream sources, feeds, patches, and dependencies and can run lengthy firmware builds. Do not launch a full workflow or execute a build script just to validate a change.
- Never add credentials or print secret values. Preserve GitHub Actions secret references and avoid exposing them in logs or artifacts.
- Keep documentation consistent with the repository's existing concise, Chinese-language README and comments when updating user-facing project documentation.

## Validation

- For changed Bash scripts, run `bash -n <changed-script>`; for `/bin/sh` scripts, run `sh -n <changed-script>`. Do not execute build customization scripts locally: they modify the OpenWrt source tree and may download or patch external content.
- For workflow changes, use `actionlint` if it is already available. Otherwise, review the YAML structure and expressions without adding tooling solely for a one-off check.
- For `testSeq` changes, check the selected sequence's `@` headings, ordering, Kconfig entries, and final blank line. There is no repository-local unit-test suite or standalone OpenWrt build environment.
