class BackgroundLdapImportJob < ApplicationJob
    # Chosen at each enqueue: the queues the Solid Queue worker polls (= ThecoreBackgroundJobs.queue_name(:default)).
    queue_as { "#{ENV["COMPOSE_PROJECT_NAME"].presence || "notset"}_default" }
  
    def perform
        ThecoreAuthCommons.import_ldap_users_task
    end
end