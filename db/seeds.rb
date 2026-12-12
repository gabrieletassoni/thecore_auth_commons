puts "Loading ThecoreAuthCommons seeds"

# Needing this since in the rake task is not aeger loaded
Zeitwerk::Loader.eager_load_all

ThecoreAuthCommons.seed_first_admin

@values = {
    predicates: %i[can cannot],
    actions: %i[manage create read update destroy],
    targets: ApplicationRecord.subclasses.map {|d| d.to_s.underscore}.to_a.unshift("all")
}

def fill table
    model = table.to_s.classify.constantize
    model.reset_column_information
    puts " - Filling table #{table} with #{@values[table].count} elements:"
    @values[table].each do |name|
        puts "   - Name: #{name}"
        model.find_or_create_by name: name
    end
end

fill :predicates
fill :actions
fill :targets

# The LDAP user import's schedule (AUTH-081): blank = off; an admin sets a cron expression per
# installation, and thecore_background_jobs turns it into the recurring BackgroundLdapImportJob.
Thecore::Seed.save_setting :schedules, :cron_for_background_ldap_import_job, ""
