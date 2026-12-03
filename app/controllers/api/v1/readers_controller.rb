# frozen_string_literal: true

module Api
  module V1
    class ReadersController < ApplicationController
      include Pagination

      def index
        readers, meta = paginate(Reader.order(:card_number))
        render json: { data: readers.map { ReaderSerializer.new(it) }, meta: }
      end

      def show
        reader = Reader.preload(active_borrowings: :book).find_by!(card_number: params.expect(:card_number))
        render json: { data: ReaderSerializer.new(reader, active_borrowings: true) }
      end

      def create
        reader = Reader.create!(expect_string_attributes(:reader, %i[card_number name email]))
        render json: { data: ReaderSerializer.new(reader) }, status: :created
      end
    end
  end
end
