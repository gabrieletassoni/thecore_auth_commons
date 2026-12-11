# frozen_string_literal: true

require 'test_helper'

# This gem's db/seeds.rb and generate_secure_password (seam "Seeds and first admin").
class SeedVocabulariesTest < ActiveSupport::TestCase
  test 'AUTH-027 the seeds fill the vocabularies once' do
    [PermissionRole, Permission, Predicate, Action, Target].each(&:delete_all)
    # an admin exists, so the seed's first admin writes no password file under the Dummy app
    User.create!(email: 'existing@example.com', admin: true, password: 'Existing#1',
                 password_confirmation: 'Existing#1')
    seeds = ThecoreAuthCommons::Engine.root.join('db/seeds.rb')

    2.times { capture_io { load seeds } }

    assert_equal %w[can cannot], Predicate.order(:id).pluck(:name)
    assert_equal %w[manage create read update destroy], Action.order(:id).pluck(:name)
    assert_equal 'all', Target.order(:id).first.name
    assert_equal %w[action ldap_server otp_challenge permission permission_role predicate role role_user target user],
                 Target.where.not(name: 'all').pluck(:name).sort
    assert_equal 11, Target.count
  end

  test 'AUTH-026 generated passwords have the asked length and every character class' do
    passwords = Array.new(200) { ThecoreAuthCommons.generate_secure_password(4) }

    passwords.each do |password|
      assert_match(/\A[a-zA-Z0-9!@#$%&*?\-_+=]{4}\z/, password)
      assert_match(/[a-z]/, password)
      assert_match(/[A-Z]/, password)
      assert_match(/\d/, password)
      assert_match(/[!@#$%&*?\-_+=]/, password)
    end
    assert_equal 20, ThecoreAuthCommons.generate_secure_password.length
  end

  test 'AUTH-026 a length below 4 is refused' do
    error = assert_raises(ArgumentError) { ThecoreAuthCommons.generate_secure_password(3) }

    assert_equal 'Length must be at least 4', error.message
  end
end
