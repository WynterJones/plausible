# Wynter's Self-Hosted Plausible Fork (`WynterJones/plausible`)

Forked from [`plausible/analytics`](https://github.com/plausible/analytics) at **`v3.2.2`** (`MIX_ENV=ce`, AGPLv3 Community Edition) and deployed on Railway (`Other` project) at `https://stats.wynter.ai`.

## Branch Layout

- `master`: clean mirror of `upstream/master` (`plausible/analytics`). Never commit custom changes here.
- `wynter` (default branch): `v3.2.2` + minimal Railway/Wynter customizations.

## Customizations on `wynter`

1. **`railway/clickhouse/`**: ClickHouse `24.12-alpine` Dockerfile, dual-stack IPv6+IPv4 network config (`railway-network.xml`), low-resource limits (`low-resources.xml`), and `railway.json` for the `plausible-clickhouse` service.
2. **`Dockerfile`, `railway.json` & `rel/docker-entrypoint.sh`**: Removed `VOLUME /var/lib/plausible` (Railway forbids `VOLUME` directives in Dockerfiles), added Railway healthcheck config (`/api/health`), automatic Postgres + ClickHouse database creation/migration retry loop (`AUTO_MIGRATE=true`), and one-time owner account bootstrap (`WYNTER_OWNER_EMAIL` / `WYNTER_OWNER_PASSWORD`) on boot.
3. **`config/runtime.exs` & `lib/plausible/wynter_provisioning.ex` & `lib/plausible_web/controllers/api/wynter_sites_controller.ex`**: Private bearer-token site provisioning endpoint (`GET` / `POST /api/v1/wynter/sites`) and `ensure_stats_api_key/1` helper for CLI automation.

## Updating from Upstream

```bash
cd /Users/wynterjones/Work/plausible
git fetch upstream --tags
git checkout wynter
git merge <new-tag>        # e.g. v3.2.3
# Resolve any conflicts (keep railway/*, WYNTER_FORK.md, wynter_provisioning*, etc.)
git push origin wynter
```

Railway watches the `wynter` branch and automatically rebuilds `plausible` (and `plausible-clickhouse` if `railway/clickhouse/**` changed).
