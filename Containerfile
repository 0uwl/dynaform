# uv is only a build tool: it is copied in through a bind mount for the one
# RUN that installs dependencies, so it never lands in the image. Pinned by
# digest and bumped by Dependabot, like the base image below.
FROM ghcr.io/astral-sh/uv:0.13.10@sha256:a3ea1357342c1a4bf9a0c53a3deb1b55379aefa037338d8113d5771efa01774f AS uv

# Pinned by digest so a rebuild of the same commit produces the same image.
# Debian security fixes arrive through this digest: Dependabot bumps it
# (.github/dependabot.yml), and the Trivy scan reports what the current one
# carries.
FROM python:3.12-slim@sha256:a0f57064cbdcd6285fa45f51237ab0b35ea8ebaed06a1f5973e89e19dfb86704

RUN useradd --create-home --uid 1000 dynaform
WORKDIR /app

# Dependencies install from uv.lock (--locked fails the build if it is stale
# against pyproject.toml) into /app/.venv, which PATH puts first.
#
# The base image's pip is removed too. Nothing at run time needs it --
# gunicorn runs the app -- and Trivy reads the PEP 770 SBOM pip ships,
# reporting CVEs against the packages it vendors. A runtime that cannot
# install packages is the better shape anyway.
ENV UV_COMPILE_BYTECODE=1 UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=never \
    PATH="/app/.venv/bin:$PATH"
COPY pyproject.toml uv.lock ./
RUN --mount=from=uv,source=/uv,target=/bin/uv \
    uv sync --locked --no-dev --no-install-project --no-cache \
    && pip uninstall --yes pip

COPY gunicorn.conf.py .
COPY app/ app/

# Mount point for the operator's own templates. Created empty and owned by the
# app user so a bind mount is optional: with nothing mounted the picker simply
# has nothing to list.
ENV TEMPLATE_DIR=/templates
RUN mkdir -p /templates && chown dynaform:dynaform /templates

# Set by CI from the git tag; last so a new version doesn't bust the layer cache
ARG VERSION=dev
ENV DYNAFORM_VERSION=$VERSION

USER dynaform
EXPOSE 8000

# Bind address, port, workers and logging come from gunicorn.conf.py.
CMD ["gunicorn", "app:create_app()"]
