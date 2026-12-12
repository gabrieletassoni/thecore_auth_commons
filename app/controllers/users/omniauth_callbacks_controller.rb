# app/controllers/users/omniauth_callbacks_controller.rb
class Users::OmniauthCallbacksController < Devise::OmniauthCallbacksController
  def google
    callback 'Google', from_params, 'google'
  end

  def microsoft
    callback 'Microsoft Entra ID', from_params, 'entra_id'
  end

  # The log says only the provider and the outcome; a refusal shows a generic, translated message,
  # never the email (AUTH-067, AUTH-069).
  def callback name, from_params, provider
    user = ThecoreAuthCommons.check_user(from_params[:email], from_params[:name], from_params[:surname], provider,
                                         uid: from_params[:uid])

    return refuse(name) if user.blank?

    Rails.logger.info "OAuth #{name}: signed in"
    sign_out_all_scopes
    flash[:notice] = t 'devise.omniauth_callbacks.success', kind: name
    sign_in_and_redirect user, event: :authentication
  end

  def refuse(name)
    Rails.logger.info "OAuth #{name}: refused"
    flash[:alert] = t 'thecore_auth_commons.oauth.refused', kind: name
    redirect_to new_user_session_path
  end

  def from_params
    @from_params ||= {
      uid: auth.uid,
      email: auth.info.email,
      # Google and Entra ID name these keys differently
      name: auth.info.given_name.presence || auth.info.first_name.presence || auth.info.name,
      surname: auth.info.family_name.presence || auth.info.last_name.presence || auth.info.surname
    }
  end

  def auth
    @auth ||= request.env['omniauth.auth']
  end
end
