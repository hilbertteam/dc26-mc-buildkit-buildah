# GitLab Runners — установка

Helm values для установки GitLab Runner в кластер `tsy-cluster`.

## Файлы

### BuildKit

| Файл | Helm release | `privileged` | Тег | Описание |
|------|-------------|-------------|-----|----------|
| `values-buildkit.yaml` | `gitlab-runner-buildkit` | `true` | `buildkit` | Daemonless — buildkitd запускается внутри job pod |
| `values-buildkit-rootless-daemonless.yaml` | `gitlab-runner-buildkit-rootless-daemonless` | `false` | `buildkit-rootless` | Rootless daemonless — user namespaces + `--oci-worker-no-process-sandbox` |
| `values-buildkit-daemon.yaml` | `gitlab-runner-buildkit-daemon` | `false` | `buildkit-daemon` | Daemon mode — job pod полностью unprivileged, `--mount=type=cache` работает |
| `buildkitd.yaml` | — | — | — | StatefulSet + Service для daemon mode (rootless) |

### Buildah

| Файл | Helm release | Storage driver | Тег | Описание |
|------|-------------|---------------|-----|----------|
| `values-buildah.yaml` | `gitlab-runner-buildah` | vfs | `buildah` | Базовый rootless — максимальная совместимость |
| `values-buildah-overlay.yaml` | `gitlab-runner-buildah-overlay` | overlay/fuse | `buildah` | fuse-overlayfs — быстрее vfs, поддержка `--jobs` |

### Сравнение вариантов BuildKit

| | Вариант 1: privileged daemonless | Вариант 2: rootless daemonless | Вариант 3: rootless daemon |
|---|---|---|---|
| `privileged` job pod | `true` | `false` | `false` |
| `privileged` buildkitd | — (встроен) | — (встроен) | `false` (rootless) |
| `allowPrivilegeEscalation` | нет | `true` | `false` |
| capabilities | нет | SETUID, SETGID, SETFCAP... | DROP ALL |
| `--oci-worker-no-process-sandbox` | нет | **да** | **да** |
| `--mount=type=cache` между запусками | нет | нет | **да** |
| mTLS | нет | нет | **да** |
| Отдельный buildkitd | нет | нет | **да** |
| Security posture | низкий | средний | **лучший** |

### Сравнение вариантов Buildah

| | vfs (базовый) | overlay (ускоренный) |
|---|---|---|
| Storage driver | vfs | fuse-overlayfs |
| `/dev/fuse` | не нужен | нужен (host_path) |
| `SYS_ADMIN` capability | нет | да |
| Параллельные RUN (`--jobs`) | нет | да |
| Скорость повторных сборок | базовая | ~2–3x быстрее |

## Предварительные требования

```bash
# Kubeconfig должен быть настроен
kubectl get nodes

# Добавить Helm repo GitLab (один раз)
helm repo add gitlab https://charts.gitlab.io
helm repo update
```

## Установка

### Вариант 1 — BuildKit privileged daemonless

```bash
kubectl create namespace gitlab-runner

helm upgrade --install gitlab-runner-buildkit gitlab/gitlab-runner \
  --namespace gitlab-runner \
  --values runners/values-buildkit.yaml \
  --wait
```

### Вариант 2 — BuildKit rootless daemonless

```bash
kubectl create namespace gitlab-runner

helm upgrade --install gitlab-runner-buildkit-rootless-daemonless gitlab/gitlab-runner \
  --namespace gitlab-runner \
  --values runners/values-buildkit-rootless-daemonless.yaml \
  --wait
```

### Вариант 3 — BuildKit daemon (рекомендуется для production)

```bash
kubectl create namespace gitlab-runner

# Шаг 0: создать и задеплоить сертификаты для mTLS

./runners/gen-tls.sh

# Шаг 1: задеплоить buildkitd (один раз)
kubectl apply -f runners/buildkitd.yaml -n gitlab-runner

# Подождать пока buildkitd будет готов
kubectl rollout status statefulset/buildkitd -n gitlab-runner

# Шаг 2: установить runner
helm upgrade --install gitlab-runner-buildkit-daemon gitlab/gitlab-runner \
  --namespace gitlab-runner \
  --values runners/values-buildkit-daemon.yaml \
  --wait
```

### Buildah (vfs — базовый)

```bash
kubectl create namespace gitlab-runner  # если ещё не создан

helm upgrade --install gitlab-runner-buildah gitlab/gitlab-runner \
  --namespace gitlab-runner \
  --values runners/values-buildah.yaml \
  --wait
```

### Buildah (overlay + fuse-overlayfs — ускоренный)

```bash
helm upgrade --install gitlab-runner-buildah-overlay gitlab/gitlab-runner \
  --namespace gitlab-runner \
  --values runners/values-buildah-overlay.yaml \
  --wait
```

> Требует наличия `/dev/fuse` на нодах (модуль `fuse` загружен на хосте).

## Проверка

```bash
# Статус всех pod-ов
kubectl get pods -n gitlab-runner

# Логи runner-ов
kubectl logs -n gitlab-runner -l app=gitlab-runner-buildkit
kubectl logs -n gitlab-runner -l app=gitlab-runner-buildkit-rootless-daemonless
kubectl logs -n gitlab-runner -l app=gitlab-runner-buildkit-daemon
kubectl logs -n gitlab-runner -l app=gitlab-runner-buildah
kubectl logs -n gitlab-runner -l app=gitlab-runner-buildah-overlay

# Логи buildkitd (вариант 3)
kubectl logs -n gitlab-runner -l app=buildkitd

# Проверить доступность /dev/fuse на нодах (для overlay варианта)
kubectl get nodes -o name | xargs -I{} kubectl debug {} \
  --image=alpine -it --attach -- ls -la /dev/fuse
```

## Обновление / перезапуск

```bash
# Применить изменения в values
helm upgrade gitlab-runner-buildkit gitlab/gitlab-runner \
  --namespace gitlab-runner \
  --values runners/values-buildkit.yaml

# Перезапустить deployment
kubectl rollout restart deployment gitlab-runner-buildkit -n gitlab-runner
kubectl rollout restart deployment gitlab-runner-buildkit-rootless-daemonless -n gitlab-runner
kubectl rollout restart deployment gitlab-runner-buildkit-daemon -n gitlab-runner
kubectl rollout restart deployment gitlab-runner-buildah -n gitlab-runner

# Перезапустить buildkitd StatefulSet (вариант 3)
kubectl rollout restart statefulset/buildkitd -n gitlab-runner
```

## Удаление

```bash
helm uninstall gitlab-runner-buildkit -n gitlab-runner
helm uninstall gitlab-runner-buildkit-rootless-daemonless -n gitlab-runner
helm uninstall gitlab-runner-buildkit-daemon -n gitlab-runner
helm uninstall gitlab-runner-buildah -n gitlab-runner
helm uninstall gitlab-runner-buildah-overlay -n gitlab-runner

# Удалить buildkitd (вариант 3)
kubectl delete -f runners/buildkitd.yaml -n gitlab-runner
```
