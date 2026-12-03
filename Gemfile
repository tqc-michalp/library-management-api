# frozen_string_literal: true

source "https://rubygems.org"

# Single source of truth for the Ruby version (also read by CI and checked by the Docker build)
ruby file: ".ruby-version"

gem "rails", "~> 8.1.4", ">= 8.1.4.1"
# Use postgresql as the database for Active Record
gem "pg", "~> 1.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"

# Database-backed Active Job adapter (background jobs and recurring tasks)
gem "solid_queue"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Swagger UI at /api-docs for docs/openapi.yaml (generated from request specs by rswag-specs)
gem "rswag-ui"
gem "ostruct" # required by rswag-ui but no longer a default gem in Ruby 4.0

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false
  # RSpec cops (ADR 31); omakase already brings rubocop-performance and rubocop-rails
  gem "rubocop-rspec", require: false

  # Testing: RSpec with FactoryBot fixtures
  gem "rspec-rails", "~> 8.1"
  gem "factory_bot_rails", "~> 6.5"
  gem "rswag-specs"
end
