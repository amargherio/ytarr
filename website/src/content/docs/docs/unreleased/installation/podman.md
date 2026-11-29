---
title: Podman Quadlet installation
description: Build Ytarr locally with Podman or operate a tagged release through a systemd Quadlet.
sidebar:
  order: 2
---

For this Unreleased version, build and run the exact local image named by `VERSION`. Do not substitute an invented GHCR image or a moving registry tag. In a released documentation version, use the exact release tag shown in that page's version notice.

## Build and install a local Quadlet

1. Build the local linux/amd64 image from the current `VERSION`:

   ```sh
   version="$(tr -d '[:space:]' < VERSION)"
   podman build --platform linux/amd64 -f deploy/Dockerfile \
     --build-arg VERSION="$version" \
     -t "localhost/ytarr:$version" .
   ```

   The Dockerfile builds the checksum-verified toolchain matching `.tool-versions` on a digest-pinned base. `just container-build` uses this same default build without a builder-image override.

2. Create a local Quadlet variation. It retains the supplied volumes, health check, and SELinux `:Z` mount, but changes `Image=` to the image built from `VERSION` and removes registry auto-update:

   ```sh
   version="$(tr -d '[:space:]' < VERSION)"
   temp_quadlet="$(mktemp)"
   sed -e "s|^Image=.*|Image=localhost/ytarr:${version}|" \
       -e '/^AutoUpdate=registry$/d' \
       deploy/ytarr.container > "$temp_quadlet"
   sudo install -d -m 0755 /etc/containers/systemd
   sudo install -m 0644 deploy/ytarr-data.volume /etc/containers/systemd/ytarr-data.volume
   sudo install -m 0644 "$temp_quadlet" /etc/containers/systemd/ytarr.container
   rm "$temp_quadlet"
   ```

3. Generate the environment file and create the bind-mounted media directory:

   ```sh
   just generate-env /tmp/ytarr.env localhost container 4000
   sudo install -d -m 0750 /etc/ytarr
   sudo install -m 0640 /tmp/ytarr.env /etc/ytarr/ytarr.env
   rm /tmp/ytarr.env
   sudo install -d -o 10001 -g 10001 /srv/ytarr/downloads
   ```

   Replace `localhost` with the trusted-network host name before exposing the service. Keep `/etc/ytarr/ytarr.env` private. The Quadlet keeps SQLite in the persistent `ytarr-data.volume`, mounts `/srv/ytarr/downloads` at `/downloads:Z`, and checks `/health/ready` on port 4000.

4. Start and inspect it with systemd:

   ```sh
   sudo systemctl daemon-reload
   sudo systemctl enable --now ytarr.service
   sudo systemctl status ytarr.service
   curl --fail http://127.0.0.1:4000/health/ready
   ```

Expected result: the service is active and the readiness request succeeds. Stop it with `sudo systemctl stop ytarr.service`. If Podman reports a label or permission failure, recheck the `:Z` mount and that UID/GID `10001` can write the host directory.

## Released images and updates

For a real release, replace the local variation's `Image=` with that release's exact GHCR tag and use the supplied `AutoUpdate=registry` convention only when that release's update policy calls for it. A local Unreleased image must never enable registry auto-update. Back up persistent state before changing images; see [backup and upgrades](../../operations/backup-and-upgrades/).