#!/bin/bash
set -euo pipefail
umask 077

address=${1:-}
output=${2:-./LeadFlowOfficeTLS}
if [[ ! "$address" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
  echo "Usage: bash scripts/create-office-certificate.sh PRIVATE_IPV4 [NEW_OUTPUT_FOLDER]" >&2
  exit 2
fi
mkdir "$output"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cat > "$work/root.cnf" <<'CONFIG'
[req]
distinguished_name = dn
x509_extensions = root_extensions
prompt = no
[dn]
CN = LeadFlow Office Browser Root
[root_extensions]
basicConstraints = critical,CA:TRUE,pathlen:0
keyUsage = critical,keyCertSign,cRLSign
subjectKeyIdentifier = hash
CONFIG

cat > "$work/host.cnf" <<CONFIG
[req]
distinguished_name = dn
prompt = no
[dn]
CN = $address
[host_extensions]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature,keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = IP:$address
CONFIG

/usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -sha256 -days 825 \
  -config "$work/root.cnf" -keyout "$work/root.key" -out "$output/LeadFlowOfficeRoot.crt"
/usr/bin/openssl req -new -newkey rsa:2048 -nodes -sha256 -config "$work/host.cnf" \
  -keyout "$work/host.key" -out "$work/host.csr"
/usr/bin/openssl x509 -req -in "$work/host.csr" -CA "$output/LeadFlowOfficeRoot.crt" -CAkey "$work/root.key" \
  -CAcreateserial -CAserial "$work/root.srl" -days 365 -sha256 -extfile "$work/host.cnf" \
  -extensions host_extensions -out "$work/host.crt"
/usr/bin/openssl verify -CAfile "$output/LeadFlowOfficeRoot.crt" "$work/host.crt"
echo "Choose an export password. Enter the same password in LeadFlow CRM."
/usr/bin/openssl pkcs12 -export -inkey "$work/host.key" -in "$work/host.crt" -out "$output/LeadFlowOfficeHost.p12"
echo "Keep LeadFlowOfficeHost.p12 on the host Mac. Share only LeadFlowOfficeRoot.crt with office computers."
