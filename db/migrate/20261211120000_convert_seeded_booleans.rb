# frozen_string_literal: true
# Thecore::Seed.save_setting stored a seeded true as "t" (Active Record's cast to a string column)
# until 3.14.0; it now stores "true" / "false" (AUTH-013, #16). Rows holding exactly "t" or "f"
# become "true" or "false". One-way: the old form is not restored.
class ConvertSeededBooleans < ActiveRecord::Migration[7.2]
  def up
    return unless table_exists?(:thecore_settings)

    execute "UPDATE thecore_settings SET raw = 'true' WHERE raw = 't'"
    execute "UPDATE thecore_settings SET raw = 'false' WHERE raw = 'f'"
  end

  def down; end
end
