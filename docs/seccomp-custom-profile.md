# Кастомный seccomp-профиль для BuildKit / Buildah

---

## 📌 Цель

Минимизировать поверхность атаки:

* не использовать `Unconfined`
* разрешить только необходимые syscalls
* сохранить работоспособность rootless сборки

---

## ⚠️ Важно

Этот профиль — **шаблон**, требует валидации:

* strace
* audit
* тесты в CI

---

## 🧠 Подход

Allowlist:

```json
"defaultAction": "SCMP_ACT_ERRNO"
```

---

## 🔧 Основные категории syscalls

### Namespace

```
unshare
clone
clone3
setns
```

### Mount

```
mount
umount2
pivot_root
chroot
```

### Новый mount API (Linux ≥ 5.2)

```
open_tree
move_mount
fsopen
fsconfig
fsmount
fspick
```

### UID/GID

```
setuid
setgid
setgroups
```

---

## 📄 Пример

```json
{
  "defaultAction": "SCMP_ACT_ERRNO",
  "syscalls": [
    {
      "names": ["read","write","open","close"],
      "action": "SCMP_ACT_ALLOW"
    },
    {
      "names": ["unshare","clone","setns"],
      "action": "SCMP_ACT_ALLOW"
    },
    {
      "names": ["mount","umount2"],
      "action": "SCMP_ACT_ALLOW"
    },
    {
      "names": ["open_tree","move_mount","fsopen","fsconfig"],
      "action": "SCMP_ACT_ALLOW"
    }
  ]
}
```

---

## 🚀 Kubernetes

```yaml
securityContext:
  seccompProfile:
    type: Localhost
    localhostProfile: buildkitd.json
```

---

## 🐞 Debug

```bash
strace -f buildkitd
```

```bash
dmesg | grep seccomp
```

---

## 📌 Вывод

* `Unconfined` — быстрый workaround
* кастомный профиль — production путь
* требует тестирования и сопровождения

