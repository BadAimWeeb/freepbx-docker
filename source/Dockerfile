FROM node:22-bookworm-slim AS node

FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

WORKDIR /usr/src

ARG ASTERISK_VERSION=22.12.0
ARG OPUS_VERSION=1.6.1
ARG OPUS_SHA256=6ffcb593207be92584df15b32466ed64bbec99109f007c82205f0194572411a1
ARG FREEPBX_BUNDLE_VERSION=17.0.33
ARG FREEPBX_BUNDLE_SHA256=57bfe353de693cd9f0f03b4e6cda68da69fd39c4beb9506fc06c8814ec40e538
ARG FREEPBX_VERSION=17.0.35
ARG FREEPBX_SHA256=42a4aa18b671650145070b28ce219fe86f373add96d0f459412ef54713aaf2aa

RUN apt-get update && apt-get -y upgrade && apt-get -y install \
  build-essential pkg-config ca-certificates cron curl wget \
  bison flex libnewt-dev libssl-dev libncurses-dev \
  subversion libsqlite3-dev libjansson-dev \
  libxml2-dev uuid uuid-dev default-libmysqlclient-dev \
  lame ffmpeg mpg123 expect nano \
  sox sqlite3 automake libtool autoconf unixodbc-dev \
  libasound2-dev libogg-dev libvorbis-dev libopusfile-dev libicu-dev libcurl4-openssl-dev \
  odbc-mariadb unixodbc \
  libical-dev libneon27-dev libsrtp2-dev libspandsp-dev libtool-bin

# Bookworm's libopusfile works with the newer libopus ABI.
RUN set -eux \
  && curl -fsSL "https://downloads.xiph.org/releases/opus/opus-${OPUS_VERSION}.tar.gz" -o opus.tar.gz \
  && echo "${OPUS_SHA256}  opus.tar.gz" | sha256sum -c - \
  && tar -xzf opus.tar.gz \
  && cd "opus-${OPUS_VERSION}" \
  && ./configure --disable-static --disable-doc --disable-extra-programs \
  && make -j"$(nproc)" \
  && make install \
  && ldconfig \
  && rm -rf "/usr/src/opus-${OPUS_VERSION}" /usr/src/opus.tar.gz

# Download and build Asterisk directly in this stage
RUN set -eux \
  && AST_BASE="https://downloads.asterisk.org/pub/telephony/asterisk/old-releases/asterisk-${ASTERISK_VERSION}" \
  && curl -fsSL "${AST_BASE}.tar.gz" -o "asterisk-${ASTERISK_VERSION}.tar.gz" \
  && curl -fsSL "${AST_BASE}.sha256" -o asterisk.sha256 \
  && sha256sum -c asterisk.sha256 \
  && tar -xzf "asterisk-${ASTERISK_VERSION}.tar.gz" \
  && cd "asterisk-${ASTERISK_VERSION}" \
  && contrib/scripts/get_mp3_source.sh \
  && contrib/scripts/install_prereq install \
  && ./configure --libdir=/usr/lib64 --localstatedir=/var --with-pjproject-bundled --with-jansson-bundled --with-opus --with-opusfile \
  && make menuselect.makeopts \
  && menuselect/menuselect --disable BUILD_NATIVE --enable format_mp3 --enable codec_opus --enable codec_silk --enable codec_siren7 --enable codec_siren14 --enable EXTRA-SOUNDS-EN-GSM --enable chan_mobile menuselect.makeopts \
  && make -j"$(nproc)" \
  && make install \
  && make samples \
  && ldconfig \
  # Create asterisk user and give permissions
  && groupadd asterisk \
  && useradd -r -d /var/lib/asterisk -g asterisk asterisk \
  && usermod -aG audio,dialout asterisk \
  && chown -R asterisk:asterisk /etc/asterisk \
  && chown -R asterisk:asterisk /var/lib/asterisk /var/log/asterisk /var/spool/asterisk \
  && chown -R asterisk:asterisk /usr/lib64/asterisk \
  && sed -i 's|;runuser|runuser|' /etc/asterisk/asterisk.conf \
  && sed -i 's|;rungroup|rungroup|' /etc/asterisk/asterisk.conf \
  && echo "/usr/lib64" >> /etc/ld.so.conf.d/x86_64-linux-gnu.conf \
  && ldconfig \
  # Keep the core XML outside the persisted /var mount for upgrades.
  && install -D -m 0644 /var/lib/asterisk/documentation/core-en_US.xml /usr/local/share/asterisk/core-en_US.xml \
  && mkdir /image_backup \
  && cp -r /var/lib/asterisk/documentation/thirdparty /image_backup/asterisk_documentation_thirdparty \
  && rm -rf "/usr/src/asterisk-${ASTERISK_VERSION}" "asterisk-${ASTERISK_VERSION}.tar.gz" asterisk.sha256

WORKDIR /usr/local/src

# The framework release is newer than the installer bundle. Keep the bundle's
# installer modules without carrying over the older framework files.
RUN set -eux \
  && MIRROR="https://mirror.freepbx.org/modules/packages" \
  && curl -fsSL "$MIRROR/freepbx/freepbx-${FREEPBX_BUNDLE_VERSION}.tgz" -o freepbx.tgz \
  && curl -fsSL "$MIRROR/framework/framework-${FREEPBX_VERSION}.tgz" -o framework.tgz \
  && printf '%s  freepbx.tgz\n%s  framework.tgz\n' "$FREEPBX_BUNDLE_SHA256" "$FREEPBX_SHA256" | sha256sum -c - \
  && mkdir freepbx \
  && tar -xzf framework.tgz -C freepbx --strip-components=1 \
  && tar -xzf freepbx.tgz -C freepbx --strip-components=1 freepbx/amp_conf/htdocs/admin/modules \
  && rm freepbx.tgz framework.tgz

COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/npm
RUN ln -s /usr/local/bin/node /usr/bin/node \
  && ln -s /usr/local/bin/node /usr/bin/nodejs \
  && ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/bin/npm \
  && ln -s /usr/local/lib/node_modules/npm/bin/npx-cli.js /usr/bin/npx

# FreePBX 17 supports Debian's PHP 8.2. PHP 8.3 is opt-in for OSS modules.
ARG PHP_VERSION=8.2
RUN set -eux \
  && case "$PHP_VERSION" in \
    8.2) ;; \
    8.3) \
      curl -fsSL https://packages.sury.org/debsuryorg-archive-keyring.deb -o /tmp/sury-keyring.deb; \
      dpkg -i /tmp/sury-keyring.deb; \
      rm /tmp/sury-keyring.deb; \
      echo 'deb [signed-by=/usr/share/keyrings/debsuryorg-archive-keyring.gpg] https://packages.sury.org/php/ bookworm main' > /etc/apt/sources.list.d/sury-php.list; \
      printf '%s\n' 'Package: php8.3-* libapache2-mod-php8.3 php-common libpcre2-*' 'Pin: origin packages.sury.org' 'Pin-Priority: 500' '' 'Package: *' 'Pin: origin packages.sury.org' 'Pin-Priority: -1' > /etc/apt/preferences.d/sury-php ;; \
    *) echo "Unsupported PHP_VERSION: $PHP_VERSION (use 8.2 or 8.3)" >&2; exit 1 ;; \
  esac \
  && apt-get update \
  && echo "postfix postfix/mailname string freepbx.localdomain" | debconf-set-selections \
  && echo "postfix postfix/main_mailer_type string 'Internet Site'" | debconf-set-selections \
  && apt-get install -y apache2 mariadb-client \
    "libapache2-mod-php${PHP_VERSION}" "php${PHP_VERSION}-cli" "php${PHP_VERSION}-curl" \
    "php${PHP_VERSION}-mysql" "php${PHP_VERSION}-gd" "php${PHP_VERSION}-mbstring" \
    "php${PHP_VERSION}-intl" "php${PHP_VERSION}-xml" "php${PHP_VERSION}-soap" \
    "php${PHP_VERSION}-bcmath" "php${PHP_VERSION}-zip" php-pear \
    ipset iptables postfix libsasl2-modules mailutils \
    certbot python3-certbot-apache logrotate \
  && update-alternatives --set php "/usr/bin/php${PHP_VERSION}" \
  && sed -i 's/\(^upload_max_filesize = \).*/\120M/; s/\(^memory_limit = \).*/\1256M/' "/etc/php/${PHP_VERSION}/apache2/php.ini" \
  && sed -i 's/^\(User\|Group\).*/\1 asterisk/; s/AllowOverride None/AllowOverride All/' /etc/apache2/apache2.conf \
  && a2enmod rewrite "php${PHP_VERSION}" \
  && echo "ServerName localhost" >> /etc/apache2/apache2.conf \
  && apache2ctl -t \
  && rm -f /var/www/html/index.html \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*

COPY odbc/odbcinst.ini /etc/odbcinst.ini
COPY odbc/odbc.ini /etc/odbc.ini
COPY postfix/main.cf /etc/postfix/main.cf
COPY logrotate/asterisk /etc/logrotate.d/asterisk
COPY entrypoint.sh entrypoint.sh

RUN sed -i "s|^smtp_sasl_password_maps.*|smtp_sasl_password_maps = texthash:/run/secrets/postfix_sasl_passwd|" /etc/postfix/main.cf \
  && mkdir -p /var/log/asterisk \
  && touch /var/log/asterisk/full \
  && chown -R asterisk:asterisk /var/log/asterisk

CMD ["/usr/bin/env", "bash", "/usr/local/src/entrypoint.sh"]
