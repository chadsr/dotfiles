# shellcheck shell=sh
# cargo's libcurl ignores the SSL_CERT_FILE of OpenShell's supervisor: give it the same bundle.
export CARGO_HTTP_CAINFO=/run/openshell-supervisor-ca/material/ca-bundle.crt
