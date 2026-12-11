# frozen_string_literal: true

require 'test_helper'

# Thecore::Seed (lib/thecore/seed.rb): the helpers every ATOM's and host's db/seeds.rb calls.
# Behaviour inventory, seam "Seeds and first admin".
class SeedTest < ActiveSupport::TestCase
  setup do
    ThecoreSettings::Setting.delete_all
    Settings.unload!
  end

  def save(namespace, key, value)
    capture_io { Thecore::Seed.save_setting(namespace, key, value) }.first
  end

  def rows(namespace, key)
    ThecoreSettings::Setting.where(ns: namespace.to_s, key: key.to_s).pluck(:raw)
  end

  test 'AUTH-014 a blank seed value writes a row with a blank value' do
    [nil, '', '  '].each_with_index do |value, i|
      save :p, "blank#{i}", value

      assert_equal [''], rows(:p, "blank#{i}"), "for #{value.inspect}"
      assert_equal '', Settings.ns(:p)["blank#{i}"].to_s
    end
  end

  test 'AUTH-014 a seeded false is stored as false, not treated as blank' do
    save :p, :falsev, false

    assert_equal ['false'], rows(:p, :falsev)
  end

  test 'AUTH-013 a seeded true is stored as true, other values as their string' do
    save :p, :truev, true
    save :p, :int, 30
    save :p, :neg, -75

    assert_equal ['true'], rows(:p, :truev)
    assert_equal ['30'], rows(:p, :int)
    assert_equal ['-75'], rows(:p, :neg)
  end

  test 'AUTH-017 the seed log names namespace, key and outcome, never the value' do
    written = save :p, :secret, 's3cret'
    kept = save :p, :secret, 'other'

    assert_equal "Seed setting p: secret written\n", written
    assert_equal "Seed setting p: secret kept\n", kept
  end

  test 'AUTH-017 a blank key seeded blank again is kept, not written' do
    save :p, :empty, nil

    assert_equal "Seed setting p: empty kept\n", save(:p, :empty, '')
  end

  test 'AUTH-018 a key deleted earlier in the same process is seeded again' do
    save :q, :one, '1'
    capture_io { Thecore::Seed.delete_setting(:q, :one) }

    save :q, :one, '2'

    assert_equal ['2'], rows(:q, :one)
    assert_equal '2', Settings.ns(:q)[:one].to_s
  end

  test 'AUTH-012 a seed value fills a missing key, ns and key as symbols or strings' do
    save :p, :str, 'x'
    save 'p', 'strkey', 'y'

    assert_equal [%w[x string]], ThecoreSettings::Setting.where(ns: 'p', key: 'str').pluck(:raw, :kind)
    assert_equal ['y'], rows(:p, :strkey)
    assert_equal 'x', Settings.ns(:p)[:str].to_s
  end

  test 'AUTH-015 a seed never overwrites a value' do
    ThecoreSettings::Setting.create!(ns: 'p', key: 'set', raw: 'a')

    save :p, :set, 'b'
    save :p, :set, nil

    assert_equal ['a'], rows(:p, :set)
  end

  test 'AUTH-016 a seed fills a blank row' do
    ThecoreSettings::Setting.create!(ns: 'p', key: 'blank', raw: '')

    save :p, :blank, 'y'

    assert_equal ['y'], rows(:p, :blank)
  end

  test 'AUTH-019 delete_setting removes every row of the key and ignores a missing one' do
    ThecoreSettings::Setting.create!(ns: 'p', key: 'str', raw: 'x')

    out, = capture_io { Thecore::Seed.delete_setting(:p, :str) }

    assert_empty rows(:p, :str)
    assert_equal "Removing setting p: str\n", out
    result = nil
    capture_io { result = Thecore::Seed.delete_setting('p', 'missing') }
    assert_equal [], result
  end
end
