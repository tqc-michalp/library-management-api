# frozen_string_literal: true

module Api
  module V1
    class BooksController < ApplicationController
      include Pagination

      STATUSES = %w[available borrowed].freeze

      def index
        books, meta = paginate(filtered_books.order(:serial_number).preload(current_borrowing: :reader))
        render json: { data: books.map { BookSerializer.new(it) }, meta: }
      end

      def show
        book = Book.preload(borrowings: :reader).find_by!(serial_number: params.expect(:serial_number))
        render json: { data: BookSerializer.new(book, history: true) }
      end

      def create
        book = Book.create!(expect_string_attributes(:book, %i[serial_number title author]))
        render json: { data: BookSerializer.new(book) }, status: :created
      end

      def destroy
        Book.find_by!(serial_number: params.expect(:serial_number)).destroy_unless_borrowed!
        head :no_content
      end

      private

      def filtered_books
        books = case string_param(:status).presence
        when nil then Book.all
        when "available" then Book.available
        when "borrowed" then Book.borrowed
        else raise InvalidParameterError.new(:status, "must be one of: #{STATUSES.join(', ')}")
        end
        query = string_param(:q)
        query.present? ? books.search(query) : books
      end
    end
  end
end
