# Shell helpers (bash + curl) to drive the web UI from the command line in the
# contracts. Usage: source script/web.sh
#
#   web_login JAR EMAIL PASSWORD          prints the HTTP status of POST /session
#   web_get   JAR PATH                    prints the body (follows redirects)
#   web_status JAR PATH                   prints only the HTTP status (no redirects)
#   web_post  JAR FORM_PAGE PATH [field=value ...]
#                                         prints the HTTP status, saves the body in $JAR.body
#                                         and the response headers (Location included) in $JAR.headers
#
# JAR is a cookie file (one browser session). The CSRF token is read from the
# csrf-token meta tag of the form page, fetched with the same cookie file.

WEB=${WEB:-http://localhost:${WEB_PORT:-3000}}

_web_csrf_token() {
  curl -s -L -b "$1" -c "$1" "$WEB$2" |
    grep -o '<meta name="csrf-token" content="[^"]*"' |
    sed -e 's/.*content="//' -e 's/"$//'
}

web_post() {
  local jar=$1 form_page=$2 path=$3
  shift 3
  local token
  token=$(_web_csrf_token "$jar" "$form_page")
  local args=(--data-urlencode "authenticity_token=$token")
  local field
  for field in "$@"; do
    args+=(--data-urlencode "$field")
  done
  curl -s -o "$jar.body" -D "$jar.headers" -w '%{http_code}\n' -b "$jar" -c "$jar" "${args[@]}" "$WEB$path"
}

web_login() {
  local jar=$1 email=$2 password=$3
  rm -f "$jar" "$jar.body" "$jar.headers"
  web_post "$jar" /session/new /session "email_address=$email" "password=$password"
}

web_get() {
  curl -s -L -b "$1" -c "$1" "$WEB$2"
}

web_status() {
  curl -s -o /dev/null -w '%{http_code}\n' -b "$1" -c "$1" "$WEB$2"
}
