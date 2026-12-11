# frozen_string_literal: true

require 'test_helper'

# AUTH-013 (#16): seeds stored true as "t" until 3.14.0; the migration turns rows holding exactly
# "t" or "f" into "true" or "false", whatever their namespace.
class SeededBooleansMigrationTest < ActiveSupport::TestCase
  test 'AUTH-013 existing t and f rows become true and false, other values stay' do
    ThecoreSettings::Setting.delete_all
    { use_time: 't', starttls: 'f', word: 'tf', upper: 'T', blank: '' }.each do |key, raw|
      ThecoreSettings::Setting.create!(ns: 'p', key: key, raw: raw)
    end

    require Dir[ThecoreAuthCommons::Engine.root.join('db/migrate/*_convert_seeded_booleans.rb')].sole
    ActiveRecord::Migration.suppress_messages { ConvertSeededBooleans.new.migrate(:up) }

    assert_equal({ 'use_time' => 'true', 'starttls' => 'false', 'word' => 'tf', 'upper' => 'T', 'blank' => '' },
                 ThecoreSettings::Setting.where(ns: 'p').pluck(:key, :raw).to_h)
  end
end
