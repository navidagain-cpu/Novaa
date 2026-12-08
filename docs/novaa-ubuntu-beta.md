# Novaa Ubuntu preview

This installer builds Novaa from a fixed Git commit using the upstream Dockerfile on a fresh Ubuntu amd64/arm64 VPS. It installs Docker via Ubuntu packages if missing, builds the frontend and backend, creates a dedicated SQLite database under /opt/novaa-beta, generates a random admin password and path, and publishes only the admin UI on 127.0.0.1:2053.

Use SSH local forwarding from your computer: `ssh -N -L 2053:127.0.0.1:2053 root@SERVER_IP`, then open the URL printed by the installer. No public admin or inbound ports are enabled. Keep credentials private. Existing x-ui installations and existing preview data are rejected. This is a source-build preview, not a tested production release; it requires internet access, Docker BuildKit and sufficient build resources. No automatic updates or data migration are performed.
