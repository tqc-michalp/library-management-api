# frozen_string_literal: true

# Puma serves the API in development, the compose demo and the production image (behind Thruster). Each value can be
# overridden with the environment variable next to it; Puma 8 defaults that already fit (persistent_timeout 65 s,
# first_data_timeout 30 s, worker_shutdown_timeout 30 s, preloading in cluster mode) are not repeated. See ADR 30.

# Threads per process. Each thread holds at most one connection per database, so config/database.yml sizes the pools
# from the same variable. Rails' default of 3 balances throughput against GVL-induced latency.
threads_count = Integer(ENV.fetch("RAILS_MAX_THREADS", 3))
threads threads_count, threads_count

# Production forks worker processes (cluster mode), each with its own thread pool and database pools, so PostgreSQL
# must accept WEB_CONCURRENCY × RAILS_MAX_THREADS connections from the web container. Everything else runs one process.
workers Integer(ENV.fetch("WEB_CONCURRENCY") { ENV["RAILS_ENV"] == "production" ? 2 : 0 })

# Thruster (production image) sets PORT to its TARGET_PORT and proxies to it. The address comes from `rails server`:
# localhost in development unless BINDING is set (compose sets 0.0.0.0 and publishes the port on 127.0.0.1 only).
port Integer(ENV.fetch("PORT", 3000))

# The largest valid request (a reader whose 255-character name is sent as escaped surrogate pairs) is about 3.4 KB,
# and under 7 KB even with every field \u-escaped. Larger bodies are refused with 413 before Rails reads them.
http_content_length_limit Integer(ENV.fetch("PUMA_HTTP_CONTENT_LENGTH_LIMIT", 64 * 1024))

# On SIGTERM Puma stops accepting connections and lets in-flight requests finish (by default it waits forever). After
# this many seconds it aborts the rest and logs every thread's backtrace. 8 s stays below Docker's default 10-second
# stop timeout, so Puma rather than SIGKILL ends a stuck request; requests here take milliseconds.
force_shutdown_after Float(ENV.fetch("PUMA_FORCE_SHUTDOWN_AFTER", 8))
shutdown_debug on_force: true

single do
  # Allow `bin/rails restart` (development).
  plugin :tmp_restart
end

# Run the Solid Queue supervisor inside of Puma for single-server deployments.
plugin :solid_queue if ENV["SOLID_QUEUE_IN_PUMA"]

# Specify the PID file. Defaults to tmp/pids/server.pid in development.
# In other environments, only set the PID file if requested.
pidfile ENV["PIDFILE"] if ENV["PIDFILE"]

# Requests Puma rejects before they reach Rails (an unknown HTTP method → 501, a malformed request → 400) and errors
# escaping the app get the same JSON envelope as every other error (docs/API.md) instead of Puma's plain-text page with
# a backtrace. Puma answers a body over the limit (413) itself, without this handler. Puma logs the error itself; the
# app is loaded by the time a request arrives.
lowlevel_error_handler { |_error, _env, status| JsonExceptionsApp.response(status) }
