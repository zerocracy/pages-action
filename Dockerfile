# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

FROM ruby:4.0.10@sha256:d5115d88dd8b35eaea515d02f12c29aba5d2c4db287016914201b2f008a76476

ARG VERSION=0.0.0
ENV PAGES_ACTION_VERSION="${VERSION}"

LABEL "repository"="https://github.com/zerocracy/pages-action"
LABEL "maintainer"="Yegor Bugayenko"
LABEL "version"="${VERSION}"

# hadolint ignore=DL3008
RUN apt-get update -y --fix-missing \
  && apt-get -y install --no-install-recommends \
    openjdk-21-jdk \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

# hadolint ignore=DL3008
RUN rm -rf /usr/lib/node_modules \
  && curl --fail --silent --show-error --location --retry 3 -o /tmp/nodesource_setup.sh https://deb.nodesource.com/setup_26.x \
  && test -s /tmp/nodesource_setup.sh \
  && bash /tmp/nodesource_setup.sh \
  && apt-get update -y --fix-missing \
  && apt-get -y install --no-install-recommends \
    nodejs \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

# hadolint ignore=DL3008
RUN apt-get update -y --fix-missing \
  && apt-get -y install --no-install-recommends \
    tidy \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

WORKDIR /home
COPY Makefile /home
COPY makes /home/makes
COPY .stylelintrc.json /home
COPY Gemfile /home
COPY Gemfile.lock /home
COPY html-minifier-config.json /home
COPY judges /home/judges
COPY sass /home/sass
COPY xsl /home/xsl
COPY js /home/js
COPY eslint.config.js /home
RUN gem install bundler --version 4.1.2 --no-document \
  && make --directory=/home --no-silent install assets

COPY entry.sh /home

ENTRYPOINT ["/home/entry.sh", "/home"]
