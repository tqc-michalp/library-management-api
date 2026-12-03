# frozen_string_literal: true

module Api
  module V1
    # POST /api/v1/books/:serial_number/return
    class ReturnsController < ApplicationController
      def create
        book = Book.find_by!(serial_number: params.expect(:serial_number))

        borrowing = ReturnBook.call(book:)
        render json: { data: BorrowingSerializer.new(borrowing) }
      end
    end
  end
end
