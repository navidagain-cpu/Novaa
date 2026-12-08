# Novaa release checklist

This fork preserves upstream licensing, Go module paths, service names, data locations and Xray dependencies. The interface brand and panel release source are Novaa. Upstream documentation and attribution remain available.

## Release gate

- Enable GitHub Actions for the fork and inspect the CI results for the proposed branch.
- Run the existing Go tests and frontend typecheck, lint, formatting, tests and build using the repository's declared toolchain.
- Validate a clean installation and an upgrade from the supported upstream version on disposable Linux hosts, including custom panel base paths, SQLite and PostgreSQL where applicable.
- Test login, two-factor authentication, language selection, Persian and Gregorian dates, dashboard, client filtering and mobile navigation.
- Verify that the PWA icon and favicon load from a custom panel base path.
- Verify that panel updates resolve this fork's release assets and existing checksum verification remains enabled.
- Preserve the original license, notices and third-party dependency sources.
- Do not install from this fork until a compatible release with verified assets and checksums has been published.

The inherited release workflow and archive names are retained for compatibility. The internal upstream version is not yet renamed or reset; choose a migration-compatible version strategy before tagging. No stable release is declared by this checklist.
