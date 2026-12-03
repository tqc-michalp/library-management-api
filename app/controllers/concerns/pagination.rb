# frozen_string_literal: true

# Offset pagination for list endpoints: `page` (>= 1) and `per_page` (1..MAX_PER_PAGE).
module Pagination
  DEFAULT_PER_PAGE = 25
  MAX_PER_PAGE = 100
  MAX_PAGE = 1_000_000

  private

  # Returns the requested page of an ordered scope and the `meta` hash for the response.
  def paginate(scope)
    page = integer_param(:page, default: 1, range: 1..MAX_PAGE)
    per_page = integer_param(:per_page, default: DEFAULT_PER_PAGE, range: 1..MAX_PER_PAGE)
    total_count = scope.count
    records = scope.limit(per_page).offset((page - 1) * per_page).to_a

    [ records, { page:, per_page:, total_count:, total_pages: total_count.fdiv(per_page).ceil } ]
  end

  def integer_param(name, default:, range:)
    return default unless params.key?(name)

    value = Integer(params[name].to_s, 10, exception: false)
    return value if value && range.cover?(value)

    raise InvalidParameterError.new(name, "must be an integer between #{range.min} and #{range.max}")
  end
end
