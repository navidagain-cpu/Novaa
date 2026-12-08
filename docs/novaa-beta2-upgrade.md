# Novaa Beta 2 Docker preview upgrade

The native archives were built by run 48172553239 at revision 75dd737af810ff47d9ff068adfcfd0dd5926fe6e. The publication workflow promotes the exact successful build to a prerelease, never latest stable.

The upgrade script is intentionally limited to the original Novaa Docker preview with a single /opt/novaa-beta/db bind mount, SQLite, no extra published ports, and fail2ban off. It downloads the matching archive and checks its SHA256 and source revision, creates an Ubuntu 24.04 runtime image (the old Alpine container cannot run the glibc-linked Ubuntu binary directly), stops the original container, copies its database, starts a new container with the original name and binding, and checks HTTP readiness. No application source is compiled on the VPS. Internet access, disk space and Docker are still required. Credentials and original data are retained. The new container uses /opt/novaa-beta/db-beta2. Do not remove the old container or database before verifying the new panel.

If the release is unavailable, download the matching artifact ZIP from the successful Actions run, extract it, and pass the directory containing the archive and checksum as the script's sole argument.

Manual rollback after a successful upgrade (only if you accept losing changes made since the upgrade): docker stop novaa-beta; docker rename novaa-beta novaa-beta2-retained; docker rename novaa-beta-before-beta2 novaa-beta; docker start novaa-beta. Both database directories remain untouched. Back up or migrate new data separately before rollback. Never expose a public HTTP admin interface without IP restrictions; use HTTPS for production.

The workflow verifies Bash syntax and published archive checksums, not a live upgrade; test before production use.
