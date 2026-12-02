# Fallback for unmatched routes so clients always get the JSON error envelope.
class ErrorsController < ApplicationController
  def not_found
    render_error :not_found, "not_found", "Route not found"
  end
end
