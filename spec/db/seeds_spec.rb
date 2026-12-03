# frozen_string_literal: true

require "rails_helper"

RSpec.describe "db/seeds.rb" do
  def seed = expect { load Rails.root.join("db/seeds.rb") }.to output(/Seeds:/).to_stdout

  before { allow(Rails.env).to receive(:development?).and_return(true) }

  it "creates demo data covering history, overdue and upcoming due dates, idempotently" do
    seed
    counts = [ Book.count, Reader.count, Borrowing.count ]
    seed

    expect([ Book.count, Reader.count, Borrowing.count ]).to eq(counts)
    expect(Borrowing.where.not(returned_at: nil)).to exist
    expect(Borrowing.active.map { it.due_at.to_date - Date.current }).to include(-15, 0, 3)
  end

  it "does nothing outside development" do
    allow(Rails.env).to receive(:development?).and_return(false)

    expect { load Rails.root.join("db/seeds.rb") }.not_to change(Book, :count)
  end
end
