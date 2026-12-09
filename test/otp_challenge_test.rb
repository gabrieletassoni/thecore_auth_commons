# frozen_string_literal: true

require 'test_helper'

# Email OTP challenge (#13, docs/BEHAVIOUR_INVENTORY.md AUTH-001..AUTH-007): a six digit code
# emailed to a subject the host's eligibility rule picks, stored only as a digest. The Dummy app has
# no host models, so a User stands in for the subject and the rule is set by each test.
class OtpChallengeTest < ActiveSupport::TestCase
  PASSWORD = 'Local-Pass-123!'

  setup do
    @previous_rule = ThecoreAuthCommons.otp_eligibility
    @user = User.create!(email: 'mario.rossi@example.com', password: PASSWORD, password_confirmation: PASSWORD)
    user = @user
    # Eligible only with the right "package_code": the context the host passes through.
    ThecoreAuthCommons.otp_eligibility = lambda do |email:, package_code: nil, **|
      user if email.to_s.strip.casecmp?(user.email) && package_code == 'PKG-1'
    end
  end

  teardown { ThecoreAuthCommons.otp_eligibility = @previous_rule }

  test 'AUTH-001 an eligible email gets a six digit code stored only as a digest, valid 5 minutes' do
    freeze_time do
      challenge = OtpChallenge.issue(email: 'mario.rossi@example.com', package_code: 'PKG-1')

      assert_equal @user, challenge.subject
      assert_match(/\A\d{6}\z/, challenge.otp)
      assert_equal 5.minutes.from_now, challenge.expires_at
      stored = OtpChallenge.find(challenge.id)
      assert_nil stored.otp
      assert_not_includes stored.attributes.values.map(&:to_s), challenge.otp
      assert BCrypt::Password.new(stored.otp_digest).is_password?(challenge.otp)
    end
  end

  test 'AUTH-002 an email the rule refuses gets nothing' do
    assert_nil OtpChallenge.issue(email: 'mario.rossi@example.com', package_code: 'OTHER')
    assert_nil OtpChallenge.issue(email: 'nobody@example.com', package_code: 'PKG-1')
    assert_equal 0, OtpChallenge.count
  end

  test 'AUTH-002 nothing is issued while no rule is set' do
    ThecoreAuthCommons.otp_eligibility = nil

    assert_nil OtpChallenge.issue(email: 'mario.rossi@example.com', package_code: 'PKG-1')
    assert_equal 0, OtpChallenge.count
  end

  test 'AUTH-003 a new code for the same email replaces the older ones, spent ones included' do
    first = issue
    assert_equal :ok, OtpChallenge.verify(email: 'mario.rossi@example.com', otp: first.otp).first
    second = issue
    third = OtpChallenge.issue(email: 'MARIO.Rossi@example.com', package_code: 'PKG-1')

    assert_equal 1, OtpChallenge.count
    unless second.otp == third.otp
      assert_equal [:otp_invalid, nil],
                   OtpChallenge.verify(email: 'mario.rossi@example.com', otp: second.otp)
    end
    assert_equal [:ok, @user], OtpChallenge.verify(email: 'mario.rossi@example.com', otp: third.otp)
  end

  test "AUTH-004 the right code opens once, whatever the email's case and blanks" do
    challenge = issue

    assert_equal [:ok, @user], OtpChallenge.verify(email: '  Mario.Rossi@EXAMPLE.com ', otp: challenge.otp)
    assert_equal [:otp_invalid, nil], OtpChallenge.verify(email: 'mario.rossi@example.com', otp: challenge.otp)
  end

  test 'AUTH-005 the third wrong code exceeds the attempts, and then even the right code is refused' do
    challenge = issue
    wrong = challenge.otp == '000000' ? '111111' : '000000'

    assert_equal [:otp_invalid, nil], OtpChallenge.verify(email: 'mario.rossi@example.com', otp: wrong)
    assert_equal [:otp_invalid, nil], OtpChallenge.verify(email: 'mario.rossi@example.com', otp: wrong)
    assert_equal [:otp_attempts_exceeded, nil], OtpChallenge.verify(email: 'mario.rossi@example.com', otp: wrong)
    assert_equal [:otp_attempts_exceeded, nil],
                 OtpChallenge.verify(email: 'mario.rossi@example.com', otp: challenge.otp)
  end

  test 'AUTH-006 the right code after 5 minutes has expired' do
    challenge = issue

    travel 5.minutes + 1.second do
      assert_equal [:otp_expired, nil], OtpChallenge.verify(email: 'mario.rossi@example.com', otp: challenge.otp)
    end
  end

  test 'AUTH-007 an email with no challenge gets otp_invalid' do
    assert_equal [:otp_invalid, nil], OtpChallenge.verify(email: 'nobody@example.com', otp: '123456')
    assert_equal [:otp_invalid, nil], OtpChallenge.verify(email: nil, otp: nil)
  end

  private

  def issue
    OtpChallenge.issue(email: 'mario.rossi@example.com', package_code: 'PKG-1')
  end
end
