# app/services/ldap/authenticator.rb
module Ldap
  # Signs a user in against the LDAP servers, by priority (AUTH-049). Its log names a server only by
  # id, host and port and never carries the email nor a password (AUTH-061).
  class Authenticator
    def initialize(email:, password:)
      @password = password
      # One user per email in any letter case (AUTH-052)
      @email = email.to_s.strip.downcase
    end

    def auth_on_single_server(server)
      Rails.logger.debug("LDAP: binding as admin on #{server.log_name}")
      ldap = Net::LDAP.new(
        host: server.host,
        port: server.port,
        encryption: server.use_ssl ? :simple_tls : nil,
        auth: {
          method: :simple,
          username: server.admin_user,
          password: server.admin_password,
        },
      )

      unless ldap.bind
        Rails.logger.debug("LDAP: admin bind refused on #{server.log_name}: #{ldap.get_operation_result.message}")
        return nil
      end

      filter = Net::LDAP::Filter.eq(server.auth_field, email)
      ldap.search(base: server.base_dn, filter: filter) do |entry|
        # The user's own bind checks the password
        user_ldap = Net::LDAP.new(
          host: server.host,
          port: server.port,
          encryption: server.use_ssl ? :simple_tls : nil,
          auth: {
            method: :simple,
            username: entry.dn,
            password: password,
          },
        )

        return entry if user_ldap.bind
      end
      nil
    end

    def authenticate
      return nil if @password.blank? || @email.blank?

      LdapServer.all.each do |server|
        entry = auth_on_single_server(server)
        if entry
          Rails.logger.info("Authentication: LDAP authentication succeeded on #{server.log_name}")
          return find_or_create_user(entry, server)
        else
          Rails.logger.info("Authentication: LDAP authentication failed on #{server.log_name}")
        end
      rescue Net::LDAP::Error, SystemCallError => e
        # A server that can't be reached is skipped: the next one may answer (AUTH-050).
        Rails.logger.warn("#{server.log_name} unreachable: #{e.class}: #{e.message}")
      end

      nil
    end

    private

    attr_reader :email, :password

    def find_or_create_user(entry, server)
      ThecoreAuthCommons.align_user email, entry, server
    end
  end
end
