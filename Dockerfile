FROM node:24.20.0-bookworm-slim@sha256:ba849c60be29959425b8734d57b8b4b7d56f98edd9504c9af091d5281095a71e AS frontend

RUN apt-get update \
    && apt-get install -y --no-install-recommends --only-upgrade libpcre2-8-0 perl-base \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /build
RUN --mount=type=cache,target=/root/.npm \
    npm install --global --ignore-scripts npm@12.0.2 \
    && npm install --prefix /tmp/npm-security-patches --no-save \
      --ignore-scripts --no-audit \
      brace-expansion@5.0.11 ip-address@10.3.1 tar@7.5.21 undici@6.28.1 \
    && npm_modules="$(npm root --global)/npm/node_modules" \
    && rm -rf \
      "$npm_modules/brace-expansion" \
      "$npm_modules/ip-address" \
      "$npm_modules/tar" \
      "$npm_modules/undici" \
    && cp -a /tmp/npm-security-patches/node_modules/brace-expansion "$npm_modules/" \
    && cp -a /tmp/npm-security-patches/node_modules/ip-address "$npm_modules/" \
    && cp -a /tmp/npm-security-patches/node_modules/tar "$npm_modules/" \
    && cp -a /tmp/npm-security-patches/node_modules/undici "$npm_modules/" \
    && rm -rf /tmp/npm-security-patches \
    && npm --version
COPY package.json package-lock.json ./
RUN --mount=type=cache,target=/root/.npm \
    npm ci --ignore-scripts --no-audit --no-fund
COPY vite.config.mjs ./
COPY scripts/finalize-assets.mjs ./scripts/finalize-assets.mjs
COPY app/static ./app/static
COPY app/templates ./app/templates
RUN npm run build

FROM python:3.12.14-slim-bookworm@sha256:782412e85d0f0984994c290652577d4018aff08145c85b262bb63dc0c7522254 AS python-base

FROM python-base AS builder

WORKDIR /build
COPY requirements.lock ./
# Install once from the hashed lock. Keep Playwright and its bundled Node
# driver in a separate layer so the worker can share the rest of the venv.
RUN --mount=type=cache,target=/root/.cache/pip \
    python -m venv --without-pip /opt/venv \
    && python -m pip --python /opt/venv install --disable-pip-version-check --require-hashes -r requirements.lock \
    && site_packages=$(/opt/venv/bin/python -c 'import sysconfig; print(sysconfig.get_path("purelib"))') \
    && mkdir -p "/browser$site_packages" /browser/opt/venv/bin \
    && mv "$site_packages"/playwright* "/browser$site_packages/" \
    && mv /opt/venv/bin/playwright /browser/opt/venv/bin/

FROM python-base AS base

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1

RUN apt-get update \
    && apt-get install -y --no-install-recommends curl ca-certificates libpcre2-8-0 perl-base \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --gid 10001 app \
    && useradd --uid 10001 --gid app --create-home --shell /usr/sbin/nologin app

WORKDIR /app

# Keep frequently updated notices out of the dependency cache key.
FROM scratch AS notices
COPY LICENSE THIRD_PARTY_NOTICES.md /
COPY docs/DEPENDENCY_LICENSES.md /docs/DEPENDENCY_LICENSES.md

# The outbound proxy uses only the Python standard library.
FROM base AS egress
COPY --from=notices / ./
COPY app/__init__.py app/egress_proxy.py ./app/
USER app
CMD ["python", "-m", "app.egress_proxy"]

FROM base AS dependencies
ENV PATH="/opt/venv/bin:$PATH"
RUN mkdir -p /data/storage /data/backup-temp && chown -R app:app /app /data
COPY --from=builder /opt/venv /opt/venv

FROM dependencies AS worker
COPY --from=notices / ./
COPY app ./app
USER app
CMD ["dramatiq", "app.workers.tasks", "--processes", "1", "--threads", "4"]

FROM dependencies AS runtime
ENV PLAYWRIGHT_BROWSERS_PATH=/ms-playwright
COPY --from=builder /browser/opt/venv /opt/venv
# Both PDF paths use the headless shell. Remove the virtual display and
# its unused dependencies before committing the browser layer.
RUN playwright install --with-deps --only-shell chromium \
    && apt-get purge -y --auto-remove xvfb \
    && rm -rf /var/lib/apt/lists/*

COPY --from=notices / ./
COPY app ./app
COPY --from=frontend /build/app/static/dist ./app/static/dist
COPY migrations ./migrations
COPY scripts/start.sh ./scripts/start.sh
COPY alembic.ini ./
USER app

EXPOSE 8000
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD curl --fail http://127.0.0.1:8000/health/live || exit 1

CMD ["sh", "scripts/start.sh"]
