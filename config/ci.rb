# frozen_string_literal: true

# Run using bin/ci

CI.run do
  step "Setup", "bin/setup --skip-server"

  step "Style: Ruby", "bin/rubocop"

  step "Security: Gem audit", "bin/bundler-audit check --update"
  step "Security: Brakeman code analysis", "bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error"

  step "Tests: RSpec", "bin/rspec"
  step "Jobs: Solid Queue configuration", "bin/jobs-check"
  step "Docs: OpenAPI up to date", "RAILS_ENV=test bin/rails rswag:specs:swaggerize && git diff --exit-code docs/openapi.yaml"
end
