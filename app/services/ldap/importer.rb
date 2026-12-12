# frozen_string_literal: true

module Ldap
  # Creates and updates the users of every LDAP server (AUTH-082), through align_user. A server
  # that fails is reported and the next one imported; the run fails only when every server failed
  # (AUTH-083). The output names servers by id, host and port and gives counts, never an email
  # (AUTH-085).
  class Importer
    Result = Struct.new(:imported, :not_saved, :skipped, :locked, :unlocked, keyword_init: true)
    # userAccountControl's ACCOUNTDISABLE flag (Active Directory)
    AD_ACCOUNT_DISABLED = 0x2

    def initialize(out: $stdout)
      @out = out
    end

    def run
      servers = LdapServer.all.to_a
      say "== LDAP user import: #{servers.size} servers =="
      results = servers.map { |server| import_server(server) }
      imported = results.compact.sum(&:imported)
      say "== Done: #{imported} users imported =="
      raise ThecoreAuthCommons::LdapImportFailed, 'every LDAP server failed' if servers.any? && results.none?

      imported
    end

    private

    # The server's Result, nil when it failed.
    def import_server(server)
      return skip_unreadable(server) if server.admin_password_unreadable?

      ldap = admin_connection(server) or return

      result, seen = search(ldap, server)
      lock_users_gone(server, seen, result)
      report(server, result)
    rescue Net::LDAP::Error => e
      say "#{server.log_name} failed: #{e.message}"
    rescue SystemCallError, OpenSSL::SSL::SSLError => e
      say "#{server.log_name} failed: #{e.class}: #{e.message}"
    end

    def admin_connection(server)
      ldap = server.ldap(username: server.admin_user, password: server.admin_password)
      return ldap if ldap.bind

      say "#{server.log_name} failed: admin bind refused: #{ldap.get_operation_result.message}"
    end

    def report(server, result)
      counts = [:imported, :not_saved, :skipped, :locked, :unlocked].map do |field|
        "#{result[field]} #{field.to_s.tr('_', ' ')}"
      end
      say "#{server.log_name}: #{counts.join(', ')}"
      result
    end

    def skip_unreadable(server)
      say "#{server.log_name} skipped: its admin password can't be read (SECRET_KEY_BASE changed?)"
    end

    # net-ldap pages the search itself when the server advertises paged results (its root DSE: Active
    # Directory does); an incomplete search (size limit, any non-success result) is the server's
    # failure, never a partial success (AUTH-086).
    def search(ldap, server)
      result = Result.new(imported: 0, not_saved: 0, skipped: 0, locked: 0, unlocked: 0)
      seen = Set.new
      ldap.search(base: server.base_dn, filter: Net::LDAP::Filter.present(server.auth_field)) do |entry|
        seen << import_entry(entry, server, result)
      end
      outcome = ldap.get_operation_result
      raise Net::LDAP::Error, "search incomplete (#{outcome.code} #{outcome.message})" unless outcome.code.to_i.zero?

      [result, seen]
    end

    # The entry's email (lowercase) once handled. A disabled AD account is never created, and an
    # existing one is locked; an enabled one the import had locked is unlocked (AUTH-084).
    def import_entry(entry, server, result)
      email = entry[server.auth_field].first.to_s.strip.downcase
      disabled = disabled?(entry)
      return count(result, :skipped, email.presence) if skip?(email, disabled)

      user = ThecoreAuthCommons.align_user(email, entry, server)
      return count(result, :not_saved, email) unless user&.persisted?

      count(result, :imported, email)
      disabled ? lock(user, result) : unlock(user, result)
      email
    end

    def disabled?(entry)
      entry[:userAccountControl].first.to_i.anybits?(AD_ACCOUNT_DISABLED)
    end

    # No email, or a disabled account that was never imported
    def skip?(email, disabled)
      email.blank? || (disabled && !User.exists?(['lower(email) = ?', email]))
    end

    def count(result, field, email)
      result[field] += 1
      email
    end

    # After a complete search: the server's users it didn't return are locked (AUTH-084).
    def lock_users_gone(server, seen, result)
      User.where(auth_source: "ldap #{server.id}", locked: false).find_each do |user|
        lock(user, result) unless seen.include?(user.email.to_s.downcase)
      end
    end

    # rubocop:disable Rails/SkipsModelValidations -- the lock fields only, past the host's validations
    def lock(user, result)
      return if user.locked?

      if user.admin? && !User.where(admin: true, locked: false).where.not(id: user.id).exists?
        return say("user #{user.id} not locked: it is the last unlocked admin")
      end

      # Like align_user, past the host's validations (LDAP users may miss host fields); the last-admin
      # rule is checked above.
      user.update_columns(locked: true, locked_by_ldap: true, updated_at: Time.current)
      result.locked += 1
    end

    def unlock(user, result)
      return unless user.locked? && user.locked_by_ldap?

      user.update_columns(locked: false, locked_by_ldap: false, updated_at: Time.current)
      result.unlocked += 1
    end
    # rubocop:enable Rails/SkipsModelValidations

    def say(line)
      @out.puts line
      nil
    end
  end
end
