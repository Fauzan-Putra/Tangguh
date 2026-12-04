# Tangguh web backend image (Apache + PHP Debian variant with PDO PostgreSQL).
# Base image reference is pinned in compose/versions.env (PHP_APACHE_IMAGE).
# Build from repository root:
#   docker build -f docker/web/Dockerfile -t tangguh-web:0.1.0 .

ARG PHP_APACHE_IMAGE=php:8.3-apache-bookworm
# hadolint ignore=DL3006
FROM ${PHP_APACHE_IMAGE}

# Fallback value prevents PassEnv warnings; overridden by Compose (backend-1 / backend-2).
ENV BACKEND_NAME="backend-unset"

# Install libpq5 (runtime) and libpq-dev (build headers) for pdo_pgsql, enable OPcache
# and Apache modules, then remove build headers to keep the image small.
# Debian package versions are not hard-pinned to avoid build failures after security updates.
# hadolint ignore=DL3008
RUN apt-get update \
    && apt-get install -y --no-install-recommends libpq5 libpq-dev \
    && docker-php-ext-install -j"$(nproc)" pdo_pgsql opcache \
    && apt-get purge -y --auto-remove libpq-dev \
    && rm -rf /var/lib/apt/lists/* \
    && a2enmod env headers \
    && mkdir -p /var/www/lab \
    && chown www-data:www-data /var/www/lab \
    && chmod 0755 /var/www/lab

COPY configs/data-web/apache/tangguh.conf /etc/apache2/sites-available/tangguh.conf
COPY configs/data-web/apache/opcache.ini /usr/local/etc/php/conf.d/99-tangguh-opcache.ini

RUN a2dissite 000-default.conf \
    && a2ensite tangguh.conf \
    && apache2ctl configtest

EXPOSE 80
