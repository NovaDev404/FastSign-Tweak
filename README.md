# FastSign NexRevokeDNS

A Theos Jailed tweak for FastSign (`dev.fastsign.app`) that adds NexRevokeDNS Dynamic setup, persistent configuration, settings controls, and PPQ allowance requests.

## Features

- First-launch prompt to enable or skip NexRevokeDNS Dynamic.
- Requests and stores a Dynamic UID from [sideloading.net/dns](https://sideloading.net/dns/).
- Stores the enabled state and UID in FastSign's app preferences.
- Adds a NexRevokeDNS Dynamic control when the visible FastSign screen exposes a Settings label.
- Sends `POST https://dns.sideloading.net/dynamic/<uid>/allowPPQ` before the hooked install/self-update entry points continue.
- Continues the original FastSign operation if the DNS request fails, so a DNS outage does not strand an installation.

## Build

The project uses [Theos](https://github.com/theos/theos) and [Theos Jailed](https://github.com/kabiroberai/theos-jailed). The GitHub Actions workflow builds the ARM64 tweak on pushes and pull requests.

### Build the injected IPA

Run the **Build** workflow manually and provide a direct HTTPS URL to the FastSign IPA in the `ipa_url` input. The workflow downloads that IPA, injects the tweak, and uploads the resulting IPA as an artifact.

You can also build locally after installing Theos and Theos Jailed:

```sh
make clean package TARGET_IPA=/path/to/FastSign.ipa
```

The resulting IPA is written to `packages/`.

## Important implementation notes

FastSign is a compiled SwiftUI app. The tweak uses runtime inspection to locate Objective-C-visible methods on FastSign's `FastSign.InstallRun` and `FastSign.SelfUpdateModel` classes. It only hooks zero-argument methods with a `void` return type and install/update-like selector names. The selected selectors are logged with the `[NexRevokeDNS]` prefix.

This is intentionally conservative: if a compatible method cannot be identified, the tweak logs that no install hook was found instead of guessing at a method signature. The settings entry is injected into a visible view whose accessibility/text tree contains “Settings”; SwiftUI layout changes may require adjusting that detection.

The first build should be treated as an integration build. Check the device log for the discovered hook selectors and confirm the real FastSign install and self-update flows before relying on PPQ preflight behaviour.

## Compatibility

- Target bundle: `dev.fastsign.app`
- Target executable: `FastSign`
- Target minimum iOS: 17.0
- Build architecture: ARM64

## Privacy

The Dynamic UID is stored locally in FastSign's standard preferences. It is sent only to the NexRevokeDNS Dynamic endpoint when the feature is enabled and a hooked installation/update entry point is called.