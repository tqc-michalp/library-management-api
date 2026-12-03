# frozen_string_literal: true

# Text columns validated for presence and ApplicationRecord::MAX_TEXT_LENGTH: the model and the database must accept
# and reject the same values. `value` builds a valid value of the given length in characters (multibyte by default,
# so the database counts characters as Ruby does, not bytes).
RSpec.shared_examples "a checked text column" do |column, value: ->(length) { "ł" * length }|
  let(:max) { ApplicationRecord::MAX_TEXT_LENGTH }
  let(:record) { create(described_class.model_name.singular) }

  def write_bypassing_model(record, sql) = described_class.where(id: record.id).update_all(sql)

  it "validates #{column} up to the shared maximum length" do
    expect(errors_on(record.dup.tap { it[column] = value.(max) }, column)).to be_empty
    expect(errors_on(record.dup.tap { it[column] = value.(max + 1) }, column)).to include(/too long/)
  end

  it "stores #{column} up to the same length in the database, and rejects longer values with validations bypassed" do
    write_bypassing_model(record, [ "#{column} = ?", value.(max) ])
    expect(record.reload[column].length).to eq(max)

    expect { write_bypassing_model(record, [ "#{column} = ?", value.(max + 1) ]) }
      .to raise_error(ActiveRecord::StatementInvalid, /#{described_class.table_name}_#{column}_not_blank_max_length/)
  end

  it "rejects a blank #{column} in the database with validations bypassed" do
    expect { write_bypassing_model(record, "#{column} = '   '") }
      .to raise_error(ActiveRecord::StatementInvalid, /#{described_class.table_name}_#{column}_not_blank_max_length/)
  end
end
