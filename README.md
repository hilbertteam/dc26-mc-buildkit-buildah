# Buildah vs BuildKit — мастер-класс

Практическое сравнение инструментов rootless сборки контейнеров в GitLab CI/CD на Yandex Cloud Kubernetes. Альтернатива Docker-in-Docker (DinD).

---

## Сценарии

### Сценарий 1 — Buildah VFS (базовый)

**Что делаем:** сборка `Dockerfile.simple` через Buildah с драйвером `vfs`.

**На что смотрим:**
- Время сборки (особенно повторной — кеш слоёв через `BUILDAH_LAYERS=true`)
- Отсутствие `privileged=true` в pod security context
- Логи: `buildah bud` с `--storage-driver=vfs`

**Ожидаемый результат:** образ успешно собран и запушен в GitLab Registry без привилегированного pod.

**Плюсы:**
- Максимальная совместимость — работает на любом K8s без дополнительных настроек
- `privileged=false` — лучший security posture среди Buildah вариантов
- Простая конфигурация

**Минусы:**
- VFS медленный — каждый слой полностью копируется на диск
- Высокое потребление дискового пространства
- Нет параллелизации RUN-инструкций

**Runner:** `values-buildah.yaml` | **Тег:** `buildah` | **Job:** `buildah:simple`

---

### Сценарий 2 — Buildah Overlay (ускоренный)

**Что делаем:** сборка `Dockerfile.simple` через Buildah с `fuse-overlayfs` вместо vfs.

**На что смотрим:**
- Сравнение времени сборки с Сценарием 1 (особенно при наличии кеша)
- Наличие `/dev/fuse` на ноде
- `SYS_ADMIN` capability в security context — обоснование компромисса

**Ожидаемый результат:** та же сборка, но быстрее за счёт copy-on-write. При повторной сборке прирост ~2–3x.

**Плюсы:**
- Значительно быстрее vfs на повторных сборках
- Copy-on-write — экономит дисковое пространство
- Поддержка `--jobs` для параллельных RUN

**Минусы:**
- Требует `/dev/fuse` на каждой ноде (модуль ядра)
- `SYS_ADMIN` capability — расширяет attack surface
- Сложнее в настройке (host_path volume)

**Runner:** `values-buildah-overlay.yaml` | **Тег:** `buildah` | **Job:** `buildah:simple:overlay`

---

### Сценарий 3 — Buildah Overlay + Parallel Jobs

**Что делаем:** сборка с `--jobs 4` — параллельное выполнение независимых RUN-инструкций.

**На что смотрим:**
- Время сборки vs Сценарий 2 (те же условия, но параллельные RUN)
- Утилизация CPU во время сборки (`kubectl top pod`)
- Применимо только к multi-stage или независимым RUN-блокам

**Ожидаемый результат:** ускорение на multi-stage образах за счёт параллелизма (аналог BuildKit).

**Плюсы:**
- Параллельная сборка без BuildKit
- Rootless + без privileged
- Registry cache через `--cache-from`/`--cache-to` (buildah 1.28+) — кеш между запусками

**Минусы:**
- Параллелизм только для независимых RUN — Dockerfile должен быть написан с учётом этого
- Требует overlay (см. Сценарий 2)
- Менее автоматичен чем BuildKit (нужно явно структурировать Dockerfile)

**Runner:** `values-buildah-overlay.yaml` | **Тег:** `buildah` | **Job:** `buildah:simple:parallel`

---

### Сценарий 4 — BuildKit Privileged Daemonless

**Что делаем:** сборка `Dockerfile.simple` через BuildKit (`buildctl-daemonless.sh`) с `privileged=true`.

**На что смотрим:**
- Время сборки vs Buildah (сравнение инструментов)
- `privileged=true` в pod — фиксируем как риск
- Параллельная сборка multi-stage из коробки (Dockerfile с несколькими FROM)

**Ожидаемый результат:** быстрая сборка, параллелизм без дополнительных флагов, но ценой `privileged=true`.

**Плюсы:**
- Максимальная скорость из коробки
- Параллельные stages без настройки
- `--mount=type=cache` не загрязняет слои образа (кеш эфемерный; в daemonless между запусками не сохраняется — аналогично Buildah 1.28+)
- Registry/S3 кеш через `--import-cache` / `--export-cache` — реальное ускорение между запусками

**Минусы:**
- `privileged=true` — полный доступ к хосту, высокий security риск
- Требует изолированного node pool для снижения риска
- `--mount=type=cache` эфемерный в daemonless — реального ускорения между запусками нет (нужен daemon mode или registry/S3 кеш)

**Runner:** `values-buildkit.yaml` | **Тег:** `buildkit` | **Job:** `buildkit:simple`

---

### Сценарий 5 — BuildKit Rootless Daemonless

**Что делаем:** сборка через BuildKit с `privileged=false` + user namespaces.

**На что смотрим:**
- Security context: `privileged=false`, `allowPrivilegeEscalation=true`, capabilities
- Сравнение security posture с Сценарием 4
- Сравнение времени с `privileged=true` — разница минимальна

**Ожидаемый результат:** та же сборка без `privileged=true`, за счёт user namespaces.

**Плюсы:**
- `privileged=false` — лучше чем Сценарий 4
- Все преимущества BuildKit сохраняются

**Минусы:**
- `allowPrivilegeEscalation=true` + capabilities (SETUID, SETGID...) — компромисс
- Сложнее в настройке чем privileged-вариант
- Требует `seccomp=Unconfined`

**Runner:** `values-buildkit-rootless.yaml` | **Тег:** `buildkit` | **Job:** `buildkit:simple`

---

### Сценарий 6 — BuildKit Daemon Mode

**Что делаем:** buildkitd деплоится как отдельный StatefulSet, job pods — чистые клиенты.

**На что смотрим:**
- Security context job pod: полностью unprivileged (`allowPrivilegeEscalation=false`, DROP ALL)
- `BUILDKIT_HOST=tcp://buildkitd:1234` в env
- Разделение: privileged-код изолирован в одном pod, остальные чистые

**Ожидаемый результат:** job pod без каких-либо привилегий — лучший security posture среди всех вариантов BuildKit.

**Плюсы:**
- Job pods полностью unprivileged — минимальный attack surface
- buildkitd переиспользуется между job-ами (тёплый кеш)
- Лучший security posture

**Минусы:**
- Требует отдельного деплоймента buildkitd
- buildkitd pod всё равно нуждается в привилегиях
- Shared buildkitd = конкуренция за ресурсы при параллельных job-ах

**Runner:** `values-buildkit-daemon.yaml` + `buildkitd.yaml` | **Тег:** `buildkit`

---

### Сценарий 7 — BuildKit S3 Cache

**Что делаем:** сборка с кешированием слоёв в Yandex Object Storage.

**На что смотрим:**
- Первая сборка: экспорт кеша в S3 (`--export-cache`)
- Вторая сборка: импорт кеша из S3 (`--import-cache`) — время должно сократиться
- S3 bucket в Yandex Cloud Console: появление объектов кеша

**Ожидаемый результат:** повторная сборка значительно быстрее за счёт слоёв из S3. Кеш переживает пересоздание runner pod.

**Плюсы:**
- Кеш переживает рестарты и замену нод
- Работает в распределённых командах (общий кеш)
- Поддержка `mode=max` — кешируются все промежуточные слои

**Минусы:**
- Требует S3-совместимого хранилища
- Дополнительные переменные в GitLab CI/CD Variables
- Сетевые задержки при загрузке кеша

**Runner:** `values-buildkit.yaml` | **Job:** `buildkit:simple:s3`, `buildkit:advanced:cached`

---

### Сценарий 8 — BuildKit SBOM + Provenance

**Что делаем:** сборка с attestations — SBOM и Provenance записываются в registry вместе с образом.

**На что смотрим:**
- SBOM: `docker buildx imagetools inspect <image> --format '{{ json .SBOM }}'`
- Provenance: `docker buildx imagetools inspect <image> --format '{{ json .Provenance }}'`
- Compliance: соответствие SLSA Level 2+

**Ожидаемый результат:** образ в registry содержит прикреплённые attestations. SBOM — полный список пакетов. Provenance — метаданные сборки (git SHA, runner, timestamp).

**Плюсы:**
- SLSA Level 2+ из коробки
- Автоматический vulnerability scanning на основе SBOM
- Compliance: SOC2, PCI DSS, supply chain security

**Минусы:**
- Только BuildKit (Buildah не поддерживает attestations)
- Небольшое увеличение времени сборки
- Требует registry с поддержкой OCI artifacts

**Runner:** `values-buildkit.yaml` | **Jobs:** `buildkit:sbom`, `buildkit:provenance`, `buildkit:attestations`

---

## Итоговое сравнение

| Сценарий | Инструмент | `privileged` | Скорость | Security | Сложность |
|---|---|---|---|---|---|
| 1. Buildah VFS | Buildah | ✗ | ★☆☆ | ★★★ | ★☆☆ |
| 2. Buildah Overlay | Buildah | ✗ | ★★☆ | ★★☆ | ★★☆ |
| 3. Buildah Parallel | Buildah | ✗ | ★★★ | ★★☆ | ★★☆ |
| 4. BuildKit Privileged | BuildKit | ✓ | ★★★ | ★☆☆ | ★☆☆ |
| 5. BuildKit Rootless | BuildKit | ✗ | ★★★ | ★★☆ | ★★☆ |
| 6. BuildKit Daemon | BuildKit | ✗* | ★★★ | ★★★ | ★★★ |
| 7. BuildKit S3 Cache | BuildKit | ✓/✗ | ★★★ | — | ★★☆ |
| 8. BuildKit SBOM/Provenance | BuildKit | ✓/✗ | ★★☆ | ★★★ | ★☆☆ |

*job pod — полностью unprivileged; buildkitd pod — rootless с capabilities
