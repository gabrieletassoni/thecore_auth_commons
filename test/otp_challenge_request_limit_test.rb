# frozen_string_literal: true

require 'test_helper'

# Email OTP request limit (#13, docs/BEHAVIOUR_INVENTORY.md AUTH-009, AUTH-010): at most
# ThecoreAuthCommons.otp_request_limit codes per email within otp_request_window (3 per 30 minutes
# by default); a code the host could not deliver is discarded and counts nothing.
class OtpChallengeRequestLimitTest < ActiveSupport::TestCase
  PASSWORD = 'Local-Pass-123!'

  setup do
    @previous_rule = ThecoreAuthCommons.otp_eligibility
    user = User.create!(email: 'mario.rossi@example.com', password: PASSWORD, password_confirmation: PASSWORD)
    ThecoreAuthCommons.otp_eligibility = lambda do |email:, access_code: nil, **|
      user if email.to_s.strip.casecmp?(user.email) && access_code == 'ACC-1'
    end
  end

  teardown { ThecoreAuthCommons.otp_eligibility = @previous_rule }

  test 'AUTH-009 the request beyond the limit in the window raises, with the time until the oldest leaves it' do
    start = Time.current.change(usec: 0)
    3.times { |i| travel_to(start + i.minutes) { issue } }

    travel_to(start + 10.minutes) do
      error = assert_raises(OtpChallenge::RequestsExceeded) do
        OtpChallenge.issue(email: 'MARIO.rossi@example.com', access_code: 'ACC-1')
      end
      # The oldest request (t = 0) leaves the 30 minute window 20 minutes after t = 10.
      assert_equal 20.minutes.to_i, error.retry_after
      assert_equal start + 30.minutes, error.retry_at
    end
    assert_equal 3, OtpChallenge.count

    travel_to(start + 30.minutes + 1.second) { assert_kind_of OtpChallenge, issue }
  end

  test 'AUTH-009 refused emails count nothing toward the limit' do
    5.times { OtpChallenge.issue(email: 'mario.rossi@example.com', access_code: 'OTHER') }

    3.times { assert_kind_of OtpChallenge, issue }
  end

  test 'AUTH-009 the limit and the window come from the configuration, a nil limit turns it off' do
    previous = [ThecoreAuthCommons.otp_request_limit, ThecoreAuthCommons.otp_request_window]
    ThecoreAuthCommons.otp_request_limit = 1
    ThecoreAuthCommons.otp_request_window = 1.minute
    issue
    error = assert_raises(OtpChallenge::RequestsExceeded) { issue }
    assert_operator error.retry_after, :<=, 60

    ThecoreAuthCommons.otp_request_limit = nil
    assert_kind_of OtpChallenge, issue
  ensure
    ThecoreAuthCommons.otp_request_limit, ThecoreAuthCommons.otp_request_window = previous
  end

  test 'AUTH-010 a discarded code (the host could not deliver it) neither verifies nor counts' do
    issue
    issue
    undelivered = issue
    undelivered.discard

    assert_equal [:otp_invalid, nil], OtpChallenge.verify(email: 'mario.rossi@example.com', otp: undelivered.otp)
    assert_kind_of OtpChallenge, issue
  end

  private

  def issue
    OtpChallenge.issue(email: 'mario.rossi@example.com', access_code: 'ACC-1')
  end
end
