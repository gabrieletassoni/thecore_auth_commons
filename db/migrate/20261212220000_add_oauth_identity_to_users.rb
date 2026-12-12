# frozen_string_literal: true

# The provider's own id of an OAuth user (Google `sub`, Entra ID tenant + object id), stored at the
# first sign-in and matched afterwards instead of the email (AUTH-070, #40): an email claim can be
# changed or reused, the id can't. NULL for users that never signed in through OAuth.
class AddOauthIdentityToUsers < ActiveRecord::Migration[8.1]
  def change
    change_table :users, bulk: true do |t|
      t.string :oauth_provider
      t.string :oauth_uid
      t.index [:oauth_provider, :oauth_uid], unique: true, where: 'oauth_uid IS NOT NULL'
    end
  end
end
