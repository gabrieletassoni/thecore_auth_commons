# frozen_string_literal: true

# A one-time password emailed to a subject for passwordless access (#13, docs/BEHAVIOUR_INVENTORY.md
# AUTH-001..AUTH-008). Only the bcrypt digest of the code is stored: the code itself is readable
# from the challenge `issue` returns, in memory, while the host emails it.
#
# Who may receive a code is the host's rule, ThecoreAuthCommons.otp_eligibility, a lambda taking
# the email and the request context as keywords and returning the subject or nil:
#
#   ThecoreAuthCommons.otp_eligibility = lambda do |email:, access_code: nil, **|
#     Visitor.eligible_for_otp(email, access_code)
#   end
#
# An email may be issued at most ThecoreAuthCommons.otp_request_limit codes within
# ThecoreAuthCommons.otp_request_window (3 per 30 minutes by default): beyond it `issue` raises
# OtpChallenge::RequestsExceeded, which tells when the next request is accepted. If the host cannot
# deliver the code it calls `discard`, so the code neither counts nor stays verifiable.
#
# This gem neither sends the email nor opens a session: the host emails `challenge.otp` and, after
# a successful `verify`, opens the subject's session (model_driven_api's Api::SubjectSession sits
# above this gem, so it is never referenced here).
class OtpChallenge < ApplicationRecord
  OTP_LENGTH = 6
  VALIDITY = 5.minutes
  MAX_ATTEMPTS = 3

  # Raised by `issue` when the email already had otp_request_limit codes within the window.
  # retry_at is when the oldest of them leaves the window, retry_after the whole seconds until then.
  class RequestsExceeded < StandardError
    attr_reader :retry_at

    def initialize(retry_at)
      @retry_at = retry_at
      super("OTP requests exceeded, retry at #{retry_at.iso8601}")
    end

    def retry_after
      [(retry_at - Time.current).ceil, 1].max
    end
  end

  belongs_to :subject, polymorphic: true

  has_secure_password :otp, validations: false

  # Not yet replaced by a newer code of the same email.
  scope :live, -> { where(superseded_at: nil) }

  class << self
    # A challenge for the subject the eligibility rule returns, or nil (no rule, or the rule
    # refuses): the caller answers one generic refusal that never tells what was wrong. Raises
    # RequestsExceeded when the email is over the request limit (a refused email never is).
    def issue(email:, **context)
      rule = ThecoreAuthCommons.otp_eligibility
      subject = rule&.call(email: email, **context)
      return nil unless subject

      normalized = normalize(email)
      transaction do
        of_email = lock_email(normalized)
        check_request_limit(of_email)
        # Only the latest code may open a session: every earlier one is superseded, spent ones
        # included, and kept only to be counted. A plain column flag: no validation to run.
        of_email.live.update_all(superseded_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
        create!(subject: subject, email: normalized, otp: generate_otp, expires_at: VALIDITY.from_now)
      end
    end

    # [:ok, subject], or [outcome, nil] with outcome :otp_invalid, :otp_expired or
    # :otp_attempts_exceeded.
    def verify(email:, otp:)
      challenge = live.where(email: normalize(email)).order(created_at: :desc).first
      return [:otp_invalid, nil] unless challenge

      challenge.verify(otp)
    end

    private

    # One issue at a time per email (a transaction-scoped advisory lock), so racing requests can
    # neither overrun the limit nor leave two live codes. Codes older than the window count no
    # more and are forgotten, so the table keeps only the window's rows. Answers the email's rows.
    def lock_email(normalized)
      connection.execute(sanitize_sql(['SELECT pg_advisory_xact_lock(hashtext(?))', "otp_challenges:#{normalized}"]))
      of_email = where(email: normalized)
      of_email.where(created_at: ..(Time.current - ThecoreAuthCommons.otp_request_window)).delete_all
      of_email
    end

    def check_request_limit(of_email)
      limit = ThecoreAuthCommons.otp_request_limit.to_i
      return if limit <= 0

      counted = of_email.order(:created_at).pluck(:created_at)
      return if counted.size < limit

      # The request becomes possible when enough of the oldest ones have left the window.
      raise RequestsExceeded, counted[counted.size - limit] + ThecoreAuthCommons.otp_request_window
    end

    def normalize(email)
      email.to_s.strip.downcase
    end

    def generate_otp
      SecureRandom.random_number(10**OTP_LENGTH).to_s.rjust(OTP_LENGTH, '0')
    end
  end

  # Forgets a code the host could not deliver: it neither counts toward the request limit nor can
  # be verified any more.
  def discard
    destroy!
  end

  # Under a row lock, so two racing requests can neither both spend the same attempt nor both
  # consume the code.
  def verify(candidate)
    with_lock { outcome_of(candidate) }
  end

  private

  def outcome_of(candidate)
    return [:otp_invalid, nil] if consumed_at
    return [:otp_attempts_exceeded, nil] if attempts >= MAX_ATTEMPTS
    return [:otp_expired, nil] if expires_at <= Time.current
    return consume if authenticate_otp(candidate.to_s)

    update!(attempts: attempts + 1)
    [attempts >= MAX_ATTEMPTS ? :otp_attempts_exceeded : :otp_invalid, nil]
  end

  def consume
    update!(consumed_at: Time.current)
    [:ok, subject]
  end
end
