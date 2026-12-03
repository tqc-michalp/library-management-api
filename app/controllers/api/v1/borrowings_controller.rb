# frozen_string_literal: true

module Api
  module V1
    # POST /api/v1/books/:serial_number/borrow
    class BorrowingsController < ApplicationController
      def create
        card_number = string_param(:card_number, required: true)
        book = Book.find_by!(serial_number: params.expect(:serial_number))
        reader = Reader.find_by!(card_number:)

        borrowing = BorrowBook.call(book:, reader:)
        render json: { data: BorrowingSerializer.new(borrowing) }, status: :created
      end
    end
  end
end
