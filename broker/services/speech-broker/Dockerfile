# speech-broker — Azure Container Apps image (West Europe, one warm replica)
#
# Build:  docker build -t speech-broker:1.0.0 services/speech-broker
# Run:    docker run --rm -p 8080:8080 -e BROKER_MODE=fixture \
#           -e BROKER_FIXTURES_DIR=/srv/fixtures -v "$PWD/tests/fixtures:/srv/fixtures:ro" \
#           speech-broker:1.0.0
#
# Production runs BROKER_MODE=cloud with Key Vault + Table Storage reached through the
# container app's managed identity; no secret is baked into the image.
FROM python:3.12-slim AS runtime

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /srv/broker

# Runtime deps first for layer caching. The cloud extras are production dependencies
# (Speech SDK, Table Storage, Key Vault); set INSTALL_CLOUD_EXTRAS=0 for a fixture-only image.
ARG INSTALL_CLOUD_EXTRAS=1
COPY requirements.txt requirements-cloud.txt ./
RUN pip install --requirement requirements.txt \
 && if [ "$INSTALL_CLOUD_EXTRAS" = "1" ]; then pip install --requirement requirements-cloud.txt; fi

COPY app ./app

RUN useradd --uid 10001 --create-home --shell /usr/sbin/nologin broker \
 && chown -R 10001:10001 /srv/broker

USER 10001
EXPOSE 8080

# Container Apps probes /v1/healthz (no secrets, no content).
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
  CMD ["python", "-c", "import json,urllib.request,sys; r=urllib.request.urlopen('http://127.0.0.1:8080/v1/healthz',timeout=2); sys.exit(0 if json.load(r)['status']=='ok' else 1)"]

# One worker: the broker keeps per-instance rate/concurrency accounting and runs one warm
# replica per ADR-001. --no-access-log keeps request paths out of the logs entirely.
CMD ["python", "-m", "uvicorn", "app.main:create_app", "--factory", \
     "--host", "0.0.0.0", "--port", "8080", "--workers", "1", "--no-access-log", \
     "--timeout-keep-alive", "30"]
