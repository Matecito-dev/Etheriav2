# Etheria API on the OVH VPS

This Compose project is isolated from Zezen, Stockcito, and the other VPS
services. It owns a separate PostgreSQL 18 container and named data volume.
The database has no published host port. API and download containers use an
Etheria-only Docker network and no ports are published on the host.

On the current OVH host, `api.conquestofetheria.com`,
`conquestofetheria.com`, and `www.conquestofetheria.com` already have an
Etheria route in the shared Caddy proxy, and that proxy is connected to
`etheria-edge`. Do not add a duplicate route or restart the shared proxy for a
normal Etheria release. This Compose project intentionally does not manage
another project's Caddy configuration.

## Required server setup

Create `deployment/ovh/.env` with a generated, URI-safe hexadecimal
`ETHERIA_POSTGRES_PASSWORD` and a separate long random `ADMIN_SECRET`. Do not
commit or send that file. The API also mounts the named
`etheria-world-visual-terrain` volume at `/var/lib/etheria/world-visual-terrain`
so published EWH1 files survive container replacement. Back up this volume
alongside PostgreSQL. Copy this folder inside the Etheria source checkout on
the VPS, then build the image, start PostgreSQL, run the `migrate` profile
once, then start `api` and `download`.

The API listens only on the Etheria Docker network at port 4000. If public
ingress is approved, an additive Caddy route for `api.conquestofetheria.com`
can use:

```caddyfile
api.conquestofetheria.com {
	@downloads path /downloads/*
	handle @downloads {
		reverse_proxy etheria-download:80
	}
	handle {
		reverse_proxy etheria-api:4000
	}
}
```

For a fresh host only, the shared proxy must be explicitly connected to
`etheria-edge` before the upstream names resolve. Treat that as a separate,
additive host operation and verify it before exposing the API.

The Cloudflare A record for `api.conquestofetheria.com` must point at
`167.114.169.165` before Caddy can issue/renew its public TLS certificate.
Do not change the apex or any other project's DNS records. Publish only an APK
signed with the established release keystore. Keep debug/test APKs out of the
public downloads directory; use a versioned name such as
`downloads/Etheria-<version>.apk` after release signing is configured.

To deploy a later backend build, rebuild the `etheria-api` image and recreate
only the `api` service. Keep the Postgres volume. Run Prisma migrations only
with the `migrate` profile after checking the migration diff.
