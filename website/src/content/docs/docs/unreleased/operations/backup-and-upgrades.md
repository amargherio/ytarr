---
title: Backup and upgrades
description: Back up persistent Ytarr state consistently and upgrade or roll back containers and native releases safely.
sidebar:
  order: 2
---

Back up application state before every upgrade. SQLite may use `-wal` and `-shm` sidecars, so copying only the database file is not a complete backup.

## Make a consistent backup

1. Stop the container or native service.
2. Copy the complete persistent `/data` volume (or the native state root), including SQLite sidecars and the environment-file location under your secret-handling policy.
3. Back up downloaded media separately; it is not necessarily inside `/data`.
4. Record the exact app image or native release version with the backup.

Restore the database and its matching app version together, then start the service and wait for `/health/ready`. Do not restore a live SQLite copy into a running service.

## Migrate an existing installation to Ytarr

The rebrand changes application modules, release binaries, service names, and environment variables. It does not automatically rename existing installation data or host resources. Stop the old service and make the consistent backup above before switching.

- Rename `YTDARR_*` environment variables to `YTARR_*`. Update scripts and reverse-proxy configuration that refer to the old release or service name.
- Keep the existing persistent volume: changing a Compose service or volume name can create an empty volume. Map the new `ytarr-data` volume to the existing Docker volume with `external: true` and its actual `name`, or restore the complete backup into the new volume. Apply the same preservation rule to Podman volumes.
- The container default database path is now `/data/ytarr.db`. Either keep `DATABASE_PATH` pointed at the existing database filename or rename the database and its matching `-wal` and `-shm` sidecars together while the service is stopped. Never start against a new empty database by accident.
- For native deployments, update the service unit, release paths, environment-file paths, and service account ownership together. Disable the old service before enabling `ytarr.service`; retain the old state until the new service passes readiness checks.
- Existing Oban jobs store their worker module names in SQLite. Before starting the renamed application, update those names in the backed-up database with `UPDATE oban_jobs SET worker = 'Ytarr.' || substr(worker, 8) WHERE worker LIKE 'Ytdarr.%';`. This preserves queued jobs while moving them to the renamed workers.

Start only the new service, verify `/health/ready`, and confirm that channels, settings, downloads, and queued jobs are present before removing any old installation resources.

## Upgrade containers

Use an immutable exact release tag when one exists; moving minor and `latest` tags are not equivalent to a recorded version. The Unreleased documentation path is a local build, not a promise of a registry image. Stop and back up first, then update the selected image or rebuild, start it, and verify readiness and logs. See [Docker Compose](../../installation/docker-compose/) or [Podman Quadlet](../../installation/podman/).

## Upgrade native releases

Build or download an archive for the target's exact OS/version and x86_64 architecture, then run `just deploy HOST USER ARCHIVE` with that existing archive and its adjacent `.sha256` file; deployment never builds implicitly. The checkout's `VERSION` must match the archive metadata. Before modifying the installation or stopping the service, activation verifies the archive checksum and rejects missing/invalid target metadata, version/OS/architecture mismatches, or an insufficient host glibc. It then stops the service, makes a SQLite backup, migrates, updates the active symlink, starts, and waits for readiness. A migration or readiness failure automatically restores the preceding release and database. The default retention is three releases and three backups; `YTARR_RELEASE_RETENTION` changes that retention. See [native installation](../../installation/native/) for target IDs and artifact paths.

To make an explicit rollback, run `just rollback server.example.com VERSION deployer` with a retained version. Native activation accepts prerelease suffixes, which does not make them stable publishing artifacts.

> **Repeat native secret repair:** after every provisioning or deployment attempt, including a failed activation, immediately set the deployed environment file to `root:ytarr` and mode `0640`, then verify `stat -c '%a %U:%G' /etc/ytarr/ytarr.env` reports `640 root:ytarr`. Use configured helper overrides where applicable. The supplied helpers can otherwise expose it to other local users.