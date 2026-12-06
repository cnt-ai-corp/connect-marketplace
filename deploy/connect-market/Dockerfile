# syntax=docker/dockerfile:1
# Connect Market image: the Rails node with the admin dashboard (/dashboard)
# and the seller panel (/sellers), all built from this monorepo.
#
# Build from the repository root:
#   docker build -f deploy/connect-market/Dockerfile -t connect-market .

ARG RUBY_VERSION=4.0.10
ARG NODE_VERSION=22

# Dashboards: built from packages/ so fork changes ship with the API they match.
FROM docker.io/library/node:$NODE_VERSION-slim AS dashboards
ENV CI=1
WORKDIR /src
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml turbo.json .npmrc .pnpmfile.cjs ./
COPY packages ./packages
COPY deploy/connect-market/dashboard-brand ./deploy/connect-market/dashboard-brand
RUN corepack enable && \
  pnpm install --frozen-lockfile \
    --filter "@spree/dashboard-starter..." \
    --filter "@spree/seller-dashboard-starter..." && \
  pnpm exec turbo build \
    --filter "@spree/dashboard-starter^..." \
    --filter "@spree/seller-dashboard-starter^..." \
    --filter "!@spree/cli" && \
  VITE_SPREE_ENTERPRISE_PREVIEWS=false VITE_BASE_PATH=/dashboard/ pnpm --dir packages/dashboard-starter build && \
  VITE_SPREE_ENTERPRISE_PREVIEWS=false VITE_BASE_PATH=/sellers/ pnpm --dir packages/seller-dashboard-starter build

FROM docker.io/library/ruby:$RUBY_VERSION-slim AS base
WORKDIR /src/deploy/connect-market/server
RUN apt-get update -qq && \
  apt-get install --no-install-recommends -y curl libjemalloc2 libvips && \
  ln -s /usr/lib/$(uname -m)-linux-gnu/libjemalloc.so.2 /usr/local/lib/libjemalloc.so && \
  rm -rf /var/lib/apt/lists /var/cache/apt/archives
ENV RAILS_ENV="production" \
  BUNDLE_DEPLOYMENT="1" \
  BUNDLE_PATH="/usr/local/bundle" \
  BUNDLE_WITHOUT="development:test" \
  LD_PRELOAD="/usr/local/lib/libjemalloc.so"

FROM base AS build
RUN apt-get update -qq && \
  apt-get install --no-install-recommends -y build-essential git libpq-dev libyaml-dev pkg-config zlib1g-dev && \
  rm -rf /var/lib/apt/lists /var/cache/apt/archives
# The Gemfile reads the Spree gems from ../../../spree, so the gem sources
# go in first, at the same relative place as in the repository.
COPY spree /src/spree
COPY deploy/connect-market/server/.ruby-version deploy/connect-market/server/Gemfile deploy/connect-market/server/Gemfile.lock ./
RUN bundle install && \
  rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
  bundle exec bootsnap precompile --gemfile
COPY deploy/connect-market/server ./
RUN bundle exec bootsnap precompile app/ lib/ && \
  SECRET_KEY_BASE_DUMMY=1 ./bin/rails assets:precompile

FROM base
RUN groupadd --system --gid 1000 rails && \
  useradd rails --uid 1000 --gid 1000 --create-home --shell /bin/bash
USER 1000:1000
COPY --chown=rails:rails --from=build "${BUNDLE_PATH}" "${BUNDLE_PATH}"
COPY --chown=rails:rails --from=build /src /src
COPY --chown=rails:rails --from=dashboards /src/packages/dashboard-starter/dist /src/dashboard
COPY --chown=rails:rails --from=dashboards /src/packages/seller-dashboard-starter/dist /src/seller-dashboard
ENV SPREE_DASHBOARD_DIST_PATH="/src/dashboard" \
  SPREE_SELLER_PANEL_DIST_PATH="/src/seller-dashboard"

ARG GIT_SHA=unknown
ENV CONNECT_MARKET_REVISION=$GIT_SHA

ENTRYPOINT ["./bin/docker-entrypoint"]
EXPOSE 3000
CMD ["./bin/rails", "server", "-b", "0.0.0.0"]
