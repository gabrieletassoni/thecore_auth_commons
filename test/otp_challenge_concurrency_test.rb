# frozen_string_literal: true

require 'test_helper'

# AUTH-008 (#13): verification holds a row lock, so two requests racing with the right code cannot
# both consume it. AUTH-009: issues of one email run one at a time, so racing requests cannot overrun
# the request limit. Outside a test transaction, so each thread commits on its own connection.
class OtpChallengeConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  PASSWORD = 'Local-Pass-123!'

  setup do
    @previous_rule = ThecoreAuthCommons.otp_eligibility
    @user = User.create!(email: "race-#{SecureRandom.hex(3)}@example.com", password: PASSWORD,
                         password_confirmation: PASSWORD)
    user = @user
    ThecoreAuthCommons.otp_eligibility = ->(email:, **) { user if email == user.email }
  end

  teardown do
    ThecoreAuthCommons.otp_eligibility = @previous_rule
    OtpChallenge.where(subject: @user).delete_all
    @user.destroy!
  end

  test 'AUTH-008 two simultaneous verifications of the right code open exactly one session' do
    otp = OtpChallenge.issue(email: @user.email).otp
    start = Queue.new

    outcomes = Array.new(2) do
      Thread.new do
        start.pop
        ActiveRecord::Base.connection_pool.with_connection { OtpChallenge.verify(email: @user.email, otp: otp).first }
      end
    end
    2.times { start << :go }

    assert_equal [:ok, :otp_invalid], outcomes.map(&:value).sort
  end

  test 'AUTH-009 four simultaneous requests for one email issue exactly the limit of codes' do
    # Four threads fit the Dummy app's pool of five next to the test's own connection.
    previous_limit = ThecoreAuthCommons.otp_request_limit
    ThecoreAuthCommons.otp_request_limit = 2
    start = Queue.new

    outcomes = Array.new(4) do
      Thread.new do
        start.pop
        ActiveRecord::Base.connection_pool.with_connection do
          OtpChallenge.issue(email: @user.email) ? :issued : :nil
        rescue OtpChallenge::RequestsExceeded
          :exceeded
        end
      end
    end
    4.times { start << :go }

    assert_equal [:exceeded, :exceeded, :issued, :issued], outcomes.map(&:value).sort
    assert_equal 1, OtpChallenge.live.where(email: @user.email).count
  ensure
    ThecoreAuthCommons.otp_request_limit = previous_limit
  end
end
