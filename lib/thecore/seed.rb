# Extensions to help during seeding of ThecoreSettings
module Thecore
  class Seed
    # Writes the seed's default unless the key already holds a value (behaviour inventory,
    # AUTH-012..018). It reads the row, not the cached namespace, so a key deleted earlier in the
    # same process is seeded again. Values are stored as their string (true as "true"); a blank one
    # as "". The log never shows the value: seeds carry secrets.
    def self.save_setting ns, setting, value
      row = ::ThecoreSettings::Setting.find_or_initialize_by(ns: ns.to_s, key: setting.to_s)
      raw = value.to_s.presence || ''
      written = row.new_record? || (row.raw.blank? && raw.present?)
      if written
        row.update!(raw: raw)
        ::Settings.unload!
      end
      puts "Seed setting #{ns}: #{setting} #{written ? 'written' : 'kept'}"
    end

    def self.delete_setting ns, setting
      puts "Removing setting #{ns}: #{setting}"
      ThecoreSettings::Setting.where(ns: ns, key: setting).destroy_all
    end
  end
end
