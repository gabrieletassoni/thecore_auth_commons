# frozen_string_literal: true

module Ldap
  # Creates and updates the users of every LDAP server (AUTH-082), through align_user. A server
  # that fails is reported and the next one imported; the run fails only when every server failed
  # (AUTH-083). The output names servers by id, host and port and gives counts, never an email
  # (AUTH-085).
  class Importer
    Result = Struct.new(:imported, :not_saved, :skipped, keyword_init: true)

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

      report(server, search(ldap, server))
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
      say "#{server.log_name}: #{result.imported} imported, #{result.not_saved} not saved, #{result.skipped} skipped"
      result
    end

    def skip_unreadable(server)
      say "#{server.log_name} skipped: its admin password can't be read (SECRET_KEY_BASE changed?)"
    end

    # net-ldap pages the search itself when the server advertises paged results (its root DSE: Active
    # Directory does); an incomplete search (size limit, any non-success result) is the server's
    # failure, never a partial success (AUTH-086).
    def search(ldap, server)
      result = Result.new(imported: 0, not_saved: 0, skipped: 0)
      filter = Net::LDAP::Filter.present(server.auth_field)
      ldap.search(base: server.base_dn, filter: filter) do |entry|
        import_entry(entry, server, result)
      end
      outcome = ldap.get_operation_result
      raise Net::LDAP::Error, "search incomplete (#{outcome.code} #{outcome.message})" unless outcome.code.to_i.zero?

      result
    end

    def import_entry(entry, server, result)
      email = entry[server.auth_field].first
      return result.skipped += 1 if email.blank?

      user = ThecoreAuthCommons.align_user(email, entry, server)
      user&.persisted? ? result.imported += 1 : result.not_saved += 1
    end

    def say(line)
      @out.puts line
      nil
    end
  end
end
