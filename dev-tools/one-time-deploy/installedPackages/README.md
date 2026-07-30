# Managed packages as metadata

This directory holds one `*.installedPackage-meta.xml` file per managed package, and is deployed as a unit by `dev-tools/install-packages` (default `--mode metadata`).

## Why this exists

`sf package install` installs one package per call and takes as long as the package takes — for a realistic enterprise set, 20 to 40 minutes. Do that on every pull request and ephemeral-org CI is dead on arrival.

Deploying `installedPackage` metadata instead installs the whole set in one deployment, typically in a couple of minutes. **That difference is the reason the PR gate in this repo is a real org rather than a static check.** If your gate is too slow for people to tolerate, look here first.

## File format

`ExampleNamespace.installedPackage-meta.xml`, where the filename **is** the package namespace prefix:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<InstalledPackage xmlns="http://soap.sforce.com/2006/04/metadata">
    <versionNumber>1.0</versionNumber>
    <activateRSS>false</activateRSS>
</InstalledPackage>
```

For a package that needs an installation key, add `<password>`. **Do not commit a real key** — keep those packages on the `--mode install` path, where the key comes from an environment variable.

## Getting the right values

From an org that already has the packages installed:

```bash
sf data query --use-tooling-api --target-org prod --json \
  --query "SELECT SubscriberPackage.NamespacePrefix, SubscriberPackage.Name, SubscriberPackageVersion.MajorVersion, SubscriberPackageVersion.MinorVersion FROM InstalledSubscriberPackage"
```

Or retrieve them directly:

```bash
sf project retrieve start --metadata InstalledPackage --target-org prod
```

## Order and limits

- Dependency order still matters. Deploy fails if an extension package precedes its base.
- The org's edition and features must satisfy every package. A missing feature surfaces as an install error naming a component, not the feature — check `config/project-scratch-def.json` first.
- Keep `dev-tools/packages.conf` in sync. It is the human-readable manifest and the input to `--mode install`; this directory is the machine-readable form of the same list.

Full detail: **[docs/12](../../../docs/12-managed-packages-in-scratch-orgs.md)**.
