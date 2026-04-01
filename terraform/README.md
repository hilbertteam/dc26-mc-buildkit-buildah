# Terraform — Yandex Cloud Kubernetes

Разворачивает управляемый кластер Kubernetes (`tsy-cluster`) в Yandex Cloud для мастеркласса Buildah vs BuildKit.

## Что создаётся

- VPC-сеть и подсеть `10.10.0.0/16` в зоне `ru-central1-a`
- NAT-шлюз для исходящего трафика из приватной подсети
- Kubernetes-кластер с двумя группами узлов:
  - `ng-app` — 1 фиксированный узел (2 CPU, 2 ГБ RAM) для приложений
  - `ng-runner` — автомасштабирование 0–1 узлов для GitLab CI-раннеров

## Предварительные требования

- [Terraform](https://developer.hashicorp.com/terraform/install) >= 1.0
- [Yandex Cloud CLI](https://cloud.yandex.ru/docs/cli/quickstart) — первичная настройка один раз:

```bash
yc init
```

## Развёртывание

**Шаг 1.** Получить IAM-токен и задать обязательные переменные:

```bash
export YC_TOKEN=$(yc iam create-token)
```

Создать файл `terraform.tfvars` (он gitignored и не попадёт в репозиторий):

```hcl
# terraform/terraform.tfvars
cloud_id  = "ваш-cloud-id"   # yc config get cloud-id
folder_id = "ваш-folder-id"  # yc config get folder-id
```

Или передать переменные через окружение (альтернатива tfvars):

```bash
export TF_VAR_cloud_id=$(yc config get cloud-id)
export TF_VAR_folder_id=$(yc config get folder-id)
```

**Шаг 2.** Инициализировать и применить:

```bash
terraform init && terraform apply
```

## Получение kubeconfig

После успешного `apply` (кластер поднимается ~7–10 минут):

```bash
yc managed-kubernetes cluster get-credentials --name tsy-cluster --external --force
kubectl get nodes
```

## Удаление инфраструктуры

```bash
terraform destroy
```
