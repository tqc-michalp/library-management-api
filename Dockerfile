# syntax=docker/dockerfile:1
# check=error=true

# Builds a production image by default (deployment itself is out of scope, see README).
# compose.yaml builds the same file with RAILS_ENV=development for the local demo.

# .ruby-version is the single source of the Ruby version. FROM cannot read a file, so this default repeats it;
# `bundle install` below fails the build if they differ (Gemfile: `ruby file: ".ruby-version"`).
ARG RUBY_VERSION=4.0.10
FROM docker.io/library/ruby:$RUBY_VERSION-slim AS base

# Rails app lives here
WORKDIR /rails

ARG RAILS_ENV=production
# Bundler skips a gem only when all its groups are excluded, so gems in `group :development, :test` (RSpec, RuboCop,
# Brakeman, ...) need both. compose.yaml builds with BUNDLE_WITHOUT="" to get every group.
ARG BUNDLE_WITHOUT=development:test

# Install base packages (tzdata: TZInfo reads the system zoneinfo, there is no tzinfo-data gem; ADR 27)
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y curl libjemalloc2 postgresql-client tzdata && \
    ln -s /usr/lib/$(uname -m)-linux-gnu/libjemalloc.so.2 /usr/local/lib/libjemalloc.so && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Set environment variables (production unless overridden) and enable jemalloc for reduced memory usage and latency.
ENV RAILS_ENV="${RAILS_ENV}" \
    BUNDLE_DEPLOYMENT="1" \
    BUNDLE_PATH="/usr/local/bundle" \
    BUNDLE_WITHOUT="${BUNDLE_WITHOUT}" \
    LD_PRELOAD="/usr/local/lib/libjemalloc.so"

# Throw-away build stage to reduce size of final image
FROM base AS build

# Install packages needed to build gems
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y build-essential git libpq-dev libyaml-dev pkg-config && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Install application gems
COPY vendor/* ./vendor/
COPY Gemfile Gemfile.lock .ruby-version ./

# Install the Bundler that wrote Gemfile.lock (BUNDLED WITH) instead of the one bundled with Ruby: `bundle install`
# then neither downloads it and restarts nor leaves the app running on the older default Bundler.
RUN gem install bundler --no-document --version "$(awk '/^BUNDLED WITH/ { getline; print $1 }' Gemfile.lock)" && \
    bundle install && \
    rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
    # -j 1 disable parallel compilation to avoid a QEMU bug: https://github.com/rails/bootsnap/issues/495
    bundle exec bootsnap precompile -j 1 --gemfile

# Copy application code
COPY . .

# Precompile bootsnap code for faster boot times.
# -j 1 disable parallel compilation to avoid a QEMU bug: https://github.com/rails/bootsnap/issues/495
RUN bundle exec bootsnap precompile -j 1 app/ lib/

# Final stage for app image
FROM base

# Run and own only the runtime files as a non-root user for security
RUN groupadd --system --gid 1000 rails && \
    useradd rails --uid 1000 --gid 1000 --create-home --shell /bin/bash
USER 1000:1000

# Copy built artifacts: gems, application
COPY --chown=rails:rails --from=build "${BUNDLE_PATH}" "${BUNDLE_PATH}"
COPY --chown=rails:rails --from=build /rails /rails

# Entrypoint prepares the database.
ENTRYPOINT ["/rails/bin/docker-entrypoint"]

# Production: Thruster serves on port 80 in front of Puma (compose runs Puma directly on 3000)
EXPOSE 80
CMD ["./bin/thrust", "./bin/rails", "server"]
