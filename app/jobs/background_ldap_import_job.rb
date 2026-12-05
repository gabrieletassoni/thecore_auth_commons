class BackgroundLdapImportJob < ApplicationJob
    # Chosen at each enqueue: the queue the Solid Queue worker polls (thecore ADR 0017).
    queue_as { ThecoreBackgroundJobs.queue_name(:default) }
  
    def perform
        ThecoreAuthCommons.import_ldap_users_task
    end
end