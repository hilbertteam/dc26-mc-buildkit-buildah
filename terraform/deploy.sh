#!/usr/bin/env bash
set -euo pipefail

echo "==> Получаем IAM-токен из профиля otus..."
export YC_TOKEN=$(yc --profile otus iam create-token)

echo "==> Инициализируем Terraform..."
terraform init

echo "==> Применяем конфигурацию..."
terraform apply

echo "==> Получаем kubeconfig..."
yc --profile otus managed-kubernetes cluster get-credentials \
  --name tsy-cluster --external --force

echo "==> Проверяем узлы кластера..."
kubectl get nodes
