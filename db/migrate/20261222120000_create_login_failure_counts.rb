# Failed logins per client IP and clock minute, counted by every Puma worker together (#58,
# LoginFailureThrottle). Technical table with no model on purpose: it shows neither in RailsAdmin
# nor in the API. The first failure of an IP in a minute deletes the expired rows.
class CreateLoginFailureCounts < ActiveRecord::Migration[8.1]
  def change
    create_table :login_failure_counts, primary_key: [:ip, :minute] do |t|
      # The address as the web server gives it, IPv4 or IPv6: text, because a peer may carry a zone id.
      t.string :ip, null: false
      # Minutes since the Unix epoch.
      t.bigint :minute, null: false
      t.integer :failures, null: false, default: 0
    end
    # Expired rows are looked up by minute alone.
    add_index :login_failure_counts, :minute
  end
end
