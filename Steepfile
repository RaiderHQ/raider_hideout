# Types for the plain Ruby parts: lib and app/services. Controllers, models, views and jobs aren't
# checked: without signatures for Rails there is nothing to check them against.
target :services do
  signature "sig"

  check "lib/*.rb"
  check "lib/hideout"
  check "app/services"

  library "csv"
  library "date"
  library "digest"
  library "erb"
  library "fileutils"
  library "json"
  library "logger"
  library "net-http"
  library "net-smtp"
  library "openssl"
  library "pathname"
  library "psych"
  library "securerandom"
  library "time"
  library "timeout"
  library "tmpdir"
  library "uri"
  library "yaml"
  library "zlib"

  # Start lenient, tighten over time
  configure_code_diagnostics(Steep::Diagnostic::Ruby.lenient)
end
