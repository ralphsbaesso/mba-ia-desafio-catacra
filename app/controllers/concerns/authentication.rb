module Authentication
  extend ActiveSupport::Concern

  SESSION_TTL = 30.days
  # Internal paths only ("/events/evt_x"): no scheme, no host, no "//" or "/\\"
  # prefix, no whitespace or control characters. Anything else is ignored.
  INTERNAL_PATH = %r{\A/(?![/\\])[^[:cntrl:][:space:]\\]*\z}
  MAX_RETURN_PATH_LENGTH = 2_000

  included do
    before_action :require_authentication
    helper_method :authenticated?
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private
    def authenticated?
      resume_session
    end

    def require_authentication
      resume_session || request_authentication
    end

    def resume_session
      Current.session ||= find_session_by_cookie
    end

    def find_session_by_cookie
      Session.find_by(id: cookies.signed[:session_id], created_at: SESSION_TTL.ago..) if cookies.signed[:session_id]
    end

    def request_authentication
      session[:return_to_after_authenticating] = request.url if request.get? || request.head?
      redirect_to new_session_path, alert: "Entre para continuar."
    end

    # Remembers where to go after login or sign-up, when +path+ is an internal path.
    def remember_return_path(path)
      return unless path.is_a?(String) && path.length <= MAX_RETURN_PATH_LENGTH && path.valid_encoding? &&
                    path.match?(INTERNAL_PATH)

      session[:return_to_after_authenticating] = path
    end

    def redirect_if_authenticated
      redirect_to root_path if authenticated?
    end

    def start_new_session_for(user)
      # Fresh Rails session on login (prevents fixation), keeping only the return path.
      return_to = session[:return_to_after_authenticating]
      reset_session
      session[:return_to_after_authenticating] = return_to if return_to

      user.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip).tap do |session|
        Current.session = session
        cookies.signed[:session_id] = { value: session.id, httponly: true, same_site: :lax, expires: SESSION_TTL }
      end
    end

    def terminate_session
      Current.session.destroy
      cookies.delete(:session_id)
    end
end
