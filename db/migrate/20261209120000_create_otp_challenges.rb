# Email OTP challenges (#13): one row per email, holding only the bcrypt digest of the code. The
# subject is polymorphic: the host's eligibility rule decides which records may receive a code.
class CreateOtpChallenges < ActiveRecord::Migration[7.2]
  def change
    create_table :otp_challenges do |t|
      t.references :subject, polymorphic: true, null: false
      # Stored lower-cased: issue and verify compare it case-insensitively.
      t.string :email, null: false
      t.string :otp_digest, null: false
      t.datetime :expires_at, null: false
      t.integer :attempts, null: false, default: 0
      t.datetime :consumed_at

      t.timestamps
    end
    add_index :otp_challenges, [:email, :created_at]
  end
end
