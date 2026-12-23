# FastSign NexRevokeDNS

A Theos Jailed tweak for FastSign (`dev.fastsign.app`) that adds NexRevokeDNS Dynamic setup, persistent configuration, a Library Settings entry, and PPQ allowance requests.

## Features

- First-launch prompt to enable or skip NexRevokeDNS Dynamic.
- Requests a Dynamic UID from [sideloading.net/dns](https://sideloading.net/dns/).
- Saves the first-run decision and UID in FastSign's standard app preferences. Choosing No Thanks, or cancelling UID entry during first-run setup, is saved as disabled so the prompt does not return.
- Adds a NexRevokeDNS Dynamic control when FastSign's visible Settings screen exposes the Settings label through its UIKit or accessibility hierarchy.
- Sends `POST https://dns.sideloading.net/dynamic/<uid>/allowPPQ` at the start of FastSign's shared `InstallRun.perform` path. The method accepts an optional self-update target, so this shared path is used for both app installs and FastSign self-updates.
- Waits up to 12 seconds for the PPQ response before continuing the original operation. If the endpoint is unavailable or returns an unexpected response, the original install/update still continues.

## Build

The project uses [Theos](https://github.com/theos/theos) and [Theos Jailed](https://github.com/kabiroberai/theos-jailed).

GitHub Actions builds the ARM64 tweak on pushes and pull requests. Each build uploads the standalone `FastSignDNS.dylib` as an artifact.

### Build an injected IPA

Run the **Build FastSign Tweak** workflow manually and provide a direct HTTPS download URL to the FastSign IPA in the `ipa_url` input.

The workflow packages the IPA with `CODESIGN_IPA=0 EMBED_PROFILE=0`. This is deliberate: the GitHub runner does not have your Apple signing certificate or provisioning profile, and Theos Jailed otherwise tries to use a nonexistent profile named `*`. The output is an **unsigned injected IPA**. Sign it afterwards using your own signing certificate/profile and your normal sideloading workflow before installing it.

For a local build after installing Theos and Theos Jailed:

```sh
make clean package TARGET_IPA=/path/to/FastSign.ipa CODESIGN_IPA=0 EMBED_PROFILE=0
```

The resulting IPA is written to `packages/`.

## Hook implementation

FastSign 1.2.1 (build 11) is a compiled SwiftUI app. Its install entry point is a Swift asynchronous method:

`FastSign.InstallRun.perform(source:title:options:cert:paths:password:selfUpdate:)`

The method's local Mach-O symbol is resolved from the main executable's symbol table at runtime. A small ARM64 assembly trampoline preserves the Swift method's argument registers, instance context and async context while the tweak makes the PPQ request, then branches to Substrate's original-function trampoline.

This is intentionally build-specific. If FastSign is updated and renames, changes the ABI of, or strips the local `InstallRun.perform` symbol, the hook will log that it could not find the method and will not patch a guessed address. Re-check the target symbol and function ABI against the new FastSign executable before relying on a new build.

The settings control is attached to the visible Settings view when that view exposes a matching accessibility label or UIKit text element. SwiftUI layout changes may require adjusting this detection.

## Compatibility

- Target bundle: `dev.fastsign.app`
- Target executable: `FastSign`
- Analysed app version: FastSign 1.2.1 (build 11)
- Minimum iOS: 17.0
- Architecture: ARM64

## Privacy

The Dynamic UID is stored in FastSign's standard preferences. It is sent to `dns.sideloading.net` only when NexRevokeDNS Dynamic is enabled and an installation or self-update begins.
