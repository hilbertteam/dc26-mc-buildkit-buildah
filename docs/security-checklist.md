# Чеклист безопасности для CI/CD сборки контейнеров

---

## 🔴 Критичные (блокеры для production)

### Runner Configuration

* [ ] НЕ используется Docker-in-Docker с `privileged: true`
* [ ] Раннеры запускаются в изолированном node-pool
* [ ] Настроены taints/tolerations для изоляции CI нод
* [ ] `runAsNonRoot: true` в securityContext

### Network

* [ ] NetworkPolicy ограничивает egress (разрешены только registry, object storage, необходимые API)
* [ ] Нет доступа к internal сервисам из CI pods

### Secrets

* [ ] Registry credentials хранятся в Kubernetes Secrets
* [ ] Секреты не передаются через build args
* [ ] Используется `--mount=type=secret` (BuildKit)
* [ ] Переменные GitLab с секретами masked/protected

---

## 🟡 Важные (рекомендуется)

### Security Context

* [ ] `capabilities.drop: ["ALL"]`
* [ ] `readOnlyRootFilesystem: true` (где применимо)
* [ ] Ограничены ресурсы (CPU / Memory limits)

### Image Security

* [ ] Используются доверенные базовые образы
* [ ] Регулярное обновление базовых образов
* [ ] Включено сканирование образов (Trivy / Grype)
* [ ] Используются минимальные образы (alpine, distroless) где возможно

### Audit

* [ ] Логирование всех сборок
* [ ] Аномалии мониторятся (время сборки, размер образа, частота)

---

## 🟢 Best practices (рекомендуется)

### Supply Chain Security

* [ ] Генерация SBOM для каждого образа
* [ ] Provenance attestation (BuildKit)
* [ ] Подпись образов (cosign)
* [ ] Верификация подписей при деплое

### Dockerfile

* [ ] Multi-stage build
* [ ] Используется непривилегированный пользователь (`USER`)
* [ ] Настроен `.dockerignore`
* [ ] Добавлены OCI labels (version, source, commit)

> HEALTHCHECK — опционально (operability, не security)

### CI/CD Hardening

* [ ] Protected branches
* [ ] Merge request approvals
* [ ] Security scanning в pipeline
* [ ] Dependency scanning

---

## ⚠️ Компромиссы безопасности

### Seccomp / AppArmor

В некоторых сценариях (rootless BuildKit / Buildah, nested containers):

```yaml
seccompProfile:
  type: Unconfined
```

```yaml
appArmorProfile:
  type: Unconfined
```

⚠️ Это не обязательное требование, а компромисс.

Предпочтительный порядок:

1. RuntimeDefault
2. Кастомный seccomp-профиль (Localhost)
3. Unconfined (как fallback)

Компенсирующие меры:

* Изолированный node-pool
* Network policies
* Ограниченные capabilities
* Ограниченный lifetime pod

---

### Privileged

`privileged: true` допустим только если:

* невозможно реализовать сборку в rootless режиме
* нет альтернатив

Компенсирующие меры:

* отдельный node-pool
* ephemeral ноды
* короткоживущие pods

---

## 🧪 Инструменты проверки

### Образы

```bash
trivy image myimage:latest
grype myimage:latest
```

### Dockerfile

```bash
hadolint Dockerfile
dockle myimage:latest
```

### Kubernetes

```bash
kubesec scan pod.yaml
kube-bench run --targets node
```

---

## ⚙️ Матрица возможностей (не compliance!)

| Возможность               | DinD | Buildah | BuildKit |
| ------------------------- | ---- | ------- | -------- |
| Без daemon                | ❌    | ✅       | ✅        |
| Rootless режим            | ⚠️   | ✅       | ✅        |
| Secret mounts             | ❌    | ⚠️      | ✅        |
| SBOM                      | ❌    | ⚠️      | ✅        |
| Provenance                | ❌    | ⚠️      | ✅        |
| Без privileged (частично) | ⚠️   | ✅       | ✅        |

> Это не гарантирует соответствие SOC2 / PCI DSS / SLSA.
