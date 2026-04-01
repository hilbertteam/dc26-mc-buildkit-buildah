#!/usr/bin/env bash
# =============================================================================
# gen-tls.sh — генерация mTLS сертификатов для buildkitd
# Мастер-класс: Buildah vs BuildKit
#
# Создаёт:
#   - CA (самоподписанный)
#   - Серверный сертификат (buildkitd) с SAN для K8s Service
#   - Клиентский сертификат (buildctl в job pods)
#   - K8s secrets: buildkitd-server-tls, buildkitd-client-tls
#
# Использование:
#   ./runners/gen-tls.sh
#   ./runners/gen-tls.sh --namespace my-namespace
# =============================================================================

set -euo pipefail

NAMESPACE="${NAMESPACE:-gitlab-runner}"

# Разбор аргументов
while [[ $# -gt 0 ]]; do
  case $1 in
    --namespace) NAMESPACE="$2"; shift 2 ;;
    *) echo "Unknown arg: $1"; exit 1 ;;
  esac
done

CERT_DIR=$(mktemp -d)
trap 'rm -rf "$CERT_DIR"' EXIT

# Срок действия сертификатов: 365 дней.
# CA — 3 года (перевыпуск CA требует замены обоих секретов и рестарта buildkitd).
# При истечении: запустить скрипт повторно — secrets обновятся idempotent-но,
# затем kubectl rollout restart statefulset/buildkitd -n "$NAMESPACE".
CERT_DAYS=365
CA_DAYS=1095

echo "==> Генерация mTLS сертификатов для buildkitd (namespace: ${NAMESPACE}, срок: ${CERT_DAYS} дней)"

# -----------------------------------------------------------------------------
# 1. CA
# -----------------------------------------------------------------------------
echo "--> CA"
openssl genrsa -out "$CERT_DIR/ca-key.pem" 4096 2>/dev/null
openssl req -new -x509 -days ${CA_DAYS} \
  -key "$CERT_DIR/ca-key.pem" \
  -out "$CERT_DIR/ca.pem" \
  -subj "/CN=buildkitd-ca/O=masterclass" 2>/dev/null

# -----------------------------------------------------------------------------
# 2. Серверный сертификат (buildkitd pod)
# SAN охватывает все варианты DNS-имени K8s Service
# -----------------------------------------------------------------------------
echo "--> Server cert (buildkitd)"
openssl genrsa -out "$CERT_DIR/server-key.pem" 4096 2>/dev/null
openssl req -new \
  -key "$CERT_DIR/server-key.pem" \
  -out "$CERT_DIR/server.csr" \
  -subj "/CN=buildkitd/O=masterclass" 2>/dev/null

cat > "$CERT_DIR/server-ext.cnf" <<EOF
[req]
req_extensions = v3_req
distinguished_name = req_distinguished_name
[req_distinguished_name]
[v3_req]
keyUsage = digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = @alt_names
[alt_names]
DNS.1 = buildkitd
DNS.2 = buildkitd.${NAMESPACE}
DNS.3 = buildkitd.${NAMESPACE}.svc
DNS.4 = buildkitd.${NAMESPACE}.svc.cluster.local
EOF

openssl x509 -req -days ${CERT_DAYS} \
  -in "$CERT_DIR/server.csr" \
  -CA "$CERT_DIR/ca.pem" \
  -CAkey "$CERT_DIR/ca-key.pem" \
  -CAcreateserial \
  -out "$CERT_DIR/server.pem" \
  -extfile "$CERT_DIR/server-ext.cnf" \
  -extensions v3_req 2>/dev/null

# -----------------------------------------------------------------------------
# 3. Клиентский сертификат (buildctl в job pods)
# -----------------------------------------------------------------------------
echo "--> Client cert (buildctl)"
openssl genrsa -out "$CERT_DIR/client-key.pem" 4096 2>/dev/null
openssl req -new \
  -key "$CERT_DIR/client-key.pem" \
  -out "$CERT_DIR/client.csr" \
  -subj "/CN=buildctl/O=masterclass" 2>/dev/null

cat > "$CERT_DIR/client-ext.cnf" <<EOF
[req]
req_extensions = v3_req
distinguished_name = req_distinguished_name
[req_distinguished_name]
[v3_req]
keyUsage = digitalSignature
extendedKeyUsage = clientAuth
EOF

openssl x509 -req -days ${CERT_DAYS} \
  -in "$CERT_DIR/client.csr" \
  -CA "$CERT_DIR/ca.pem" \
  -CAkey "$CERT_DIR/ca-key.pem" \
  -CAcreateserial \
  -out "$CERT_DIR/client.pem" \
  -extfile "$CERT_DIR/client-ext.cnf" \
  -extensions v3_req 2>/dev/null

# -----------------------------------------------------------------------------
# 4. K8s Secrets (idempotent через --dry-run=client | apply)
# -----------------------------------------------------------------------------
echo "--> K8s Secret: buildkitd-server-tls"
kubectl create secret generic buildkitd-server-tls \
  --namespace "$NAMESPACE" \
  --from-file=ca.pem="$CERT_DIR/ca.pem" \
  --from-file=server.pem="$CERT_DIR/server.pem" \
  --from-file=server-key.pem="$CERT_DIR/server-key.pem" \
  --dry-run=client -o yaml | kubectl apply -f -

echo "--> K8s Secret: buildkitd-client-tls"
kubectl create secret generic buildkitd-client-tls \
  --namespace "$NAMESPACE" \
  --from-file=ca.pem="$CERT_DIR/ca.pem" \
  --from-file=client.pem="$CERT_DIR/client.pem" \
  --from-file=client-key.pem="$CERT_DIR/client-key.pem" \
  --dry-run=client -o yaml | kubectl apply -f -

EXPIRY=$(date -d "+${CERT_DAYS} days" "+%Y-%m-%d" 2>/dev/null || date -v "+${CERT_DAYS}d" "+%Y-%m-%d")

echo ""
echo "✓ Готово! Secrets в namespace '${NAMESPACE}':"
echo "  buildkitd-server-tls  — CA + серверный сертификат + ключ"
echo "  buildkitd-client-tls  — CA + клиентский сертификат + ключ"
echo ""
echo "  Сертификаты действительны до: ${EXPIRY}"
echo "  Для ротации: запустить скрипт повторно, затем:"
echo "  kubectl rollout restart statefulset/buildkitd -n ${NAMESPACE}"
echo ""
echo "Следующий шаг:"
echo "  kubectl apply -f runners/buildkitd.yaml -n ${NAMESPACE}"
echo "  helm upgrade --install gitlab-runner-buildkit-daemon gitlab/gitlab-runner \\"
echo "    --namespace ${NAMESPACE} --values runners/values-buildkit-daemon.yaml --wait"
