# frozen_string_literal: true

# A one-time password emailed to a subject for passwordless access (#13, docs/BEHAVIOUR_INVENTORY.md
# AUTH-001..AUTH-008). Only the bcrypt digest of the code is stored: the code itself is readable
# from the challenge `issue` returns, in memory, while the host emails it.
#
# Who may receive a code is the host's rule, ThecoreAuthCommons.otp_eligibility, a lambda taking
# the email and the request context as keywords and returning the subject or nil:
#
#   ThecoreAuthCommons.otp_eligibility = lambda do |email:, package_code: nil, **|
#     Employee.eligible_for_otp(email, package_code)
#   end
#
# This gem neither sends the email nor opens a session: the host emails `challenge.otp` and, after
# a successful `verify`, opens the subject's session (model_driven_api's Api::SubjectSession sits
# above this gem, so it is never referenced here).
class OtpChallenge < ApplicationRecord
  OTP_LENGTH = 6
  VALIDITY = 5.minutes
  MAX_ATTEMPTS = 3

  belongs_to :subject, polymorphic: true

  has_secure_password :otp, validations: false

  scope :pending, -> { where(consumed_at: nil) }

  class << self
    # A challenge for the subject the eligibility rule returns, or nil (no rule, or the rule
    # refuses): the caller answers one generic refusal that never tells what was wrong.
    def issue(email:, **context)
      rule = ThecoreAuthCommons.otp_eligibility
      subject = rule&.call(email: email, **context)
      return nil unless subject

      normalized = normalize(email)
      transaction do
        # Only the latest code may open a session: every earlier challenge of the email goes,
        # spent ones included, so the table keeps one row per email.
        where(email: normalized).delete_all
        create!(subject: subject, email: normalized, otp: generate_otp, expires_at: VALIDITY.from_now)
      end
    end

    # [:ok, subject], or [outcome, nil] with outcome :otp_invalid, :otp_expired or
    # :otp_attempts_exceeded.
    def verify(email:, otp:)
      challenge = pending.where(email: normalize(email)).order(created_at: :desc).first
      return [:otp_invalid, nil] unless challenge

      challenge.verify(otp)
    end

    private

    def normalize(email)
      email.to_s.strip.downcase
    end

    def generate_otp
      SecureRandom.random_number(10**OTP_LENGTH).to_s.rjust(OTP_LENGTH, '0')
    end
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
