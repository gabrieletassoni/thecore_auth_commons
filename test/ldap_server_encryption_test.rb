# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

# AUTH-079 (#46): the LDAP admin password is encrypted at rest, with a key derived from
# SECRET_KEY_BASE when the host has no Active Record encryption keys of its own.
class LdapServerEncryptionTest < ActiveSupport::TestCase
  test 'AUTH-079 the admin password is stored encrypted and read back in clear' do
    server = LdapServer.create!(host: 'h', base_dn: 'dc=x', admin_password: 's3cret')

    assert_not_includes raw_password(server), 's3cret'
    assert_equal 's3cret', LdapServer.find(server.id).admin_password
  end

  test 'AUTH-079 a password stored in clear before 3.16.0 is still read, and the migration encrypts it' do
    server = LdapServer.create!(host: 'h', base_dn: 'dc=x')
    store_raw(server, 'old-clear')

    assert_equal 'old-clear', LdapServer.find(server.id).admin_password
    run_migration
    assert_not_includes raw_password(server), 'old-clear'
    assert_equal 'old-clear', LdapServer.find(server.id).admin_password
  end

  test 'AUTH-079 a password encrypted with another key is reported, never raised' do
    server = LdapServer.create!(host: 'h', base_dn: 'dc=x', admin_user: 'cn=admin')
    other = ActiveRecord::Encryption::Key.new(SecureRandom.bytes(32))
    store_raw(server, ActiveRecord::Encryption::Encryptor.new.encrypt('s3cret', key_provider:
              ActiveRecord::Encryption::KeyProvider.new(other)))

    reloaded = LdapServer.find(server.id)
    assert_predicate reloaded, :admin_password_unreadable?
    assert_nothing_raised { reloaded.inspect }
    result = reloaded.test_connection
    assert_not result.success?
    assert_equal "The stored admin password can't be read (has SECRET_KEY_BASE changed?): type it again",
                 result.message
  end

  test 'AUTH-079 sign-in skips a server whose password is unreadable, with a warning' do
    server = LdapServer.create!(host: 'h', base_dn: 'dc=x', admin_user: 'cn=admin')
    store_raw(server, ActiveRecord::Encryption::Encryptor.new.encrypt('s3cret', key_provider:
              ActiveRecord::Encryption::KeyProvider.new(ActiveRecord::Encryption::Key.new(SecureRandom.bytes(32)))))
    log = StringIO.new
    original = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(log)

    assert_nil Ldap::Authenticator.new(email: 'anna@example.com', password: 'Pass-1!').authenticate
    assert_includes log.string, "LDAP server #{server.id} (h:389) skipped: its admin password can't be read"
  ensure
    Rails.logger = original
  end

  test 'AUTH-079 the import skips a server whose password is unreadable' do
    server = LdapServer.create!(host: 'h', base_dn: 'dc=x', admin_user: 'cn=admin')
    store_raw(server, ActiveRecord::Encryption::Encryptor.new.encrypt('s3cret', key_provider:
              ActiveRecord::Encryption::KeyProvider.new(ActiveRecord::Encryption::Key.new(SecureRandom.bytes(32)))))
    out = StringIO.new

    assert_raises(ThecoreAuthCommons::LdapImportFailed) { Ldap::Importer.new(out: out).run }
    assert_includes out.string, "LDAP server #{server.id} (h:389) skipped: its admin password can't be read"
  end

  test 'AUTH-079 the key comes from SECRET_KEY_BASE alone, not from how the app builds its key generator' do
    salt = 'thecore_auth_commons/ldap_server/admin_password'
    generator = ActiveSupport::KeyGenerator.new(Rails.application.secret_key_base, iterations: 1000,
                                                                                   hash_digest_class: OpenSSL::Digest::SHA256)
    key = generator.generate_key(salt, 32)
    server = LdapServer.create!(host: 'h', base_dn: 'dc=x')
    store_raw(server, ActiveRecord::Encryption::Encryptor.new.encrypt('s3cret', key_provider:
              ActiveRecord::Encryption::KeyProvider.new(ActiveRecord::Encryption::Key.new(key))))
    other = ActiveSupport::CachingKeyGenerator.new(ActiveSupport::KeyGenerator.new('another secret', iterations: 2))

    Rails.application.stub(:key_generator, other) do
      encryption = ThecoreAuthCommons.admin_password_encryption
      decrypted = ActiveRecord::Encryption::Encryptor.new.decrypt(raw_password(server), **encryption)
      assert_equal 's3cret', decrypted
    end
  end

  private

  def raw_password(server)
    ActiveRecord::Base.connection.select_value("SELECT admin_password FROM ldap_servers WHERE id = #{server.id}")
  end

  def store_raw(server, value)
    ActiveRecord::Base.connection.exec_update('UPDATE ldap_servers SET admin_password = $1 WHERE id = $2', 'store',
                                              [value, server.id])
  end

  def run_migration
    require Dir[ThecoreAuthCommons::Engine.root.join('db/migrate/*_encrypt_ldap_server_admin_passwords.rb')].sole
    ActiveRecord::Migration.suppress_messages { EncryptLdapServerAdminPasswords.new.migrate(:up) }
  end
end
