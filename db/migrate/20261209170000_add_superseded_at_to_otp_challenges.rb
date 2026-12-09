# Email OTP request limit (#13): a new code no longer deletes the older challenges of the email, it
# marks them superseded, so the requests of the window can be counted.
class AddSupersededAtToOtpChallenges < ActiveRecord::Migration[7.2]
  def change
    add_column :otp_challenges, :superseded_at, :datetime
  end
end
