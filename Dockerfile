FROM node:24.24.0-bookworm-slim@sha256:115c0283a4266dd3efe6c0cd3841738842d8fd66fb8b4fd2eebbaee2ff7d27b8 AS frontend-deps

# Only the locked dependency install needs a package manager or the registry.
COPY scripts/install-build-npm.sh /tmp/
RUN --mount=type=cache,target=/root/.npm sh /tmp/install-build-npm.sh
WORKDIR /build
COPY --chown=node:node package.json package-lock.json ./
RUN chown node:node /build
USER node
RUN --mount=type=cache,target=/home/node/.npm,uid=1000,gid=1000 \
    npm ci --ignore-scripts --no-audit --no-fund

# Run project code offline with just Node and the installed build dependencies.
FROM debian:bookworm-slim@sha256:e67eeead736ff7bbe258ef088bff683635c561b1fcfefad0806c1df4ab49ce0e AS frontend
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get upgrade -y --no-install-recommends \
    && apt-get install -y --no-install-recommends libstdc++6 \
    && rm -rf /var/lib/apt/lists/*
COPY --from=frontend-deps /usr/local/bin/node /usr/local/bin/node
WORKDIR /build
COPY --from=frontend-deps /build/ ./
COPY vite.config.mjs ./
COPY scripts/finalize-assets.mjs ./scripts/finalize-assets.mjs
COPY app/static ./app/static
COPY app/templates ./app/templates
RUN --network=none node --run build

FROM python:3.12.16-slim-bookworm@sha256:44cf1793efa7c7a476bb0f2cff81443f4a072c90c1cb127e2924933daa3e8c64 AS python-base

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
    && DEBIAN_FRONTEND=noninteractive apt-get upgrade -y --no-install-recommends \
    && apt-get install -y --no-install-recommends curl ca-certificates \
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
