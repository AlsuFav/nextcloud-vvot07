# Nextcloud на Ubuntu 24.04 в Yandex Cloud

Контрольная работа № 2. Сайт — **http://files.vvot07.itiscl.ru/**, второй адрес — `http://<публичный IPv4>/`. Оба адреса работают на порту 80. Для этого учебного задания нужны HTTP и ветка Nextcloud 30. Используйте одноразовые пароли и тестовые данные. Удалите стенд сразу после проверки.

## Что создаётся

Один root-модуль в `main.tf` управляет пятью ресурсами в одном локальном `terraform.tfstate`.

| Ресурс | Настройки |
| --- | --- |
| Сеть и подсеть | `vvot07-nc-network`, `vvot07-nc-subnet`, `10.77.7.0/24`, по умолчанию `ru-central1-a` |
| Группа безопасности | `vvot07-nc-sg`, входящий TCP 22 и 80 от `0.0.0.0/0`, исходящий IPv4 без ограничений |
| ВМ | `vvot07-nc-vm`, Ubuntu 24.04 LTS, standard-v3, 4 vCPU по 100%, 8 ГБ, прерываемая, NAT, загрузочный network-ssd 20 ГБ |
| Запись в существующей зоне | `files.vvot07.itiscl.ru.`, A, TTL 600, значение из `network_interface[0].nat_ip_address` |

Зону `vvot07` и образ `ubuntu-2404-lts` Terraform читает через источники данных. Загрузочный диск удаляется вместе с машиной. Новый выпуск образа в том же семействе не заменяет созданную ВМ.

`playbook.yml` ставит **Nextcloud 30.0.17** из [официального архива](https://download.nextcloud.com/server/releases/nextcloud-30.0.17.tar.bz2) с проверкой [SHA-256](https://download.nextcloud.com/server/releases/nextcloud-30.0.17.tar.bz2.sha256), Apache 2.4 с mod_php, PHP 8.3 и PostgreSQL 16 из Ubuntu. Базу и роль `nextcloud` создают модули `community.postgresql`. Установка через `occ maintenance:install` от `www-data` выполняется при отсутствии `/var/www/nextcloud/config/config.php`. Пользователь — `admin`. Данные находятся в `/var/www/nextcloud-data`, вне корня сайта. В `trusted_domains` индекс 0 занимает IP, индекс 1 — имя сайта.

Шаблон `templates/nextcloud.conf.j2` задаёт виртуальный хост. Ansible включает сайт ссылкой и отключает `000-default`. Изменения настроек PHP и Apache уведомляют обработчик перезагрузки. В `verify.yml` собраны проверки без изменения сервера.

## 1. Подготовить управляющий компьютер

Понадобятся Bash или Zsh, Terraform 1.5+ (ветка 1.x), настроенный Yandex Cloud CLI, Python 3.12–3.14 с venv, OpenSSH, OpenSSL, curl и dig. Все команды выполняются из корня проекта в одном окне терминала. Для другого учебного каталога задайте соответствующее имя зоны в `locals.dns_zone_name` в `main.tf`. Для другой зоны доступности можно задать `TF_VAR_zone`. Если нужен другой ключ, замените путь `pub-key` и добавьте соответствующий закрытый ключ в SSH-агент.

Проверьте активный каталог, наличие публичной делегированной зоны, отсутствие конфликта с записью `files` и свободный диапазон подсети. При пересечении измените `subnet_cidr` на свободную частную сеть /24 до запуска.

```bash
yc config get folder-id
yc dns zone get vvot07
yc dns zone list-records vvot07
yc vpc subnet list
test -s ~/.ssh/id_ed25519.pub && test -s ~/.ssh/id_ed25519 && echo "SSH OK"
```

Если ключ защищён парольной фразой, выполните `ssh-add ~/.ssh/id_ed25519`. Для установки коллекций на управляющем компьютере используйте отдельное окружение.

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install ansible-core==2.20.12
ansible-galaxy collection install -r requirements.yml
terraform init
terraform fmt -check
terraform validate
ansible-playbook -i 'nextcloud,' playbook.yml --syntax-check
```

В последней команде временное имя используется только для проверки синтаксиса без SSH. После `apply` используется статический инвентарь с адресом ВМ.

## 2. Задать значения в окружении

```bash
export TF_VAR_folder_id="$(yc config get folder-id)"
export YC_TOKEN="$(yc iam create-token)"
export NC_DB_PASSWORD="$(openssl rand -hex 24)"
export NC_ADMIN_PASSWORD="$(openssl rand -hex 24)"
test -n "$TF_VAR_folder_id" && test -n "$YC_TOKEN" && test -n "$NC_DB_PASSWORD" && test -n "$NC_ADMIN_PASSWORD" && echo "OK"
```

Пароли сгенерируйте один раз на новую ВМ. Сохраните их в менеджере паролей, если будете закрывать терминал. Повторный запуск не меняет существующие пароли. При истечении IAM-токена обновите только `YC_TOKEN` той же командой. Не выводите токен и пароли на экран. Не публикуйте state, локальный инвентарь или содержимое серверного `config.php`.

## 3. Создать инфраструктуру и установить Nextcloud

```bash
terraform apply
```

На новом стенде проверьте `5 to add, 0 to change, 0 to destroy`, имя A-записи и TTL. Подтвердите словом `yes`. Инфраструктура тарифицируется до удаления. Сохраните этот каталог и state для дальнейших команд.

```bash
terraform output vm_public_ip
bash inventory.sh
ansible-playbook playbook.yml
```

Скрипт на управляющем компьютере считывает `terraform output -raw vm_public_ip` и `domain`, затем записывает один хост в статический `inventory.ini`. Ansible ждёт доступности SSH и завершения cloud-init. Ключ нового хоста сохраняется в локальном `.known_hosts`, смена уже известного ключа блокируется. Успех — `unreachable=0` и `failed=0`.

## 4. Проверить работу

```bash
IP="$(terraform output -raw vm_public_ip)"
dig +short files.vvot07.itiscl.ru
yc dns zone list-records vvot07
curl -sI http://files.vvot07.itiscl.ru/ | grep -Ei '^(HTTP/|Location:|Content-Type:)'
curl -sI "http://$IP/" | grep -Ei '^(HTTP/|Location:|Content-Type:)'
curl -fsS http://files.vvot07.itiscl.ru/status.php
echo
```

Адрес из DNS должен совпадать с `vm_public_ip`. Если локальный DNS не отвечает, проверьте `dig +short files.vvot07.itiscl.ru @1.1.1.1` и `dig +short files.vvot07.itiscl.ru @ns1.yandexcloud.net`. Ответ HTTP — 200 или 302 с переходом на форму входа по HTTP. У `status.php` должны быть `installed=true`, `maintenance=false` и `versionstring=30.0.17`.

Откройте в браузере адрес по имени, войдите под `admin` с паролем из `NC_ADMIN_PASSWORD`, перейдите в «Файлы». На macOS для вставки пароля можно выполнить `printf '%s' "$NC_ADMIN_PASSWORD" | pbcopy`. После вставки очистите буфер командой `pbcopy < /dev/null`. Проверьте адрес по IP в приватном окне.

```bash
ansible-playbook verify.yml --tags files
ansible-playbook verify.yml --tags apache
ansible-playbook verify.yml --tags db
```

Проверки показывают каталоги на ВМ, активный виртуальный хост, версию PostgreSQL, владельца базы, количество таблиц с префиксом `oc_` и наличие `admin`. Для запуска всех проверок сразу используйте `ansible-playbook verify.yml`.

## 5. Повторить запуск и удалить стенд

```bash
terraform apply
ansible-playbook playbook.yml
```

На неизменённом стенде ожидаются `No changes` и `changed=0 unreachable=0 failed=0` при свежем кэше apt. Повторная установка пропускается.

```bash
terraform destroy
```

Проверьте, что план удаляет только пять ресурсов этой работы, и введите `yes`. Данные на диске ВМ будут удалены. Убедитесь, что в state не осталось ресурсов, зона и её прежние записи сохранились. Кэши DNS могут некоторое время возвращать старый адрес.

```bash
terraform state list
yc dns zone list-records vvot07
unset NC_DB_PASSWORD NC_ADMIN_PASSWORD YC_TOKEN TF_VAR_folder_id IP
```

## Документация

- [Установка Nextcloud 30 в Linux и настройка Apache](https://docs.nextcloud.com/server/30/admin_manual/installation/source_installation.html)
- [Установка Nextcloud через occ](https://docs.nextcloud.com/server/30/admin_manual/installation/command_line_installation.html)
- [Модули и параметры PHP для Nextcloud 30](https://docs.nextcloud.com/server/30/admin_manual/installation/php_configuration.html)
- [Провайдер Yandex Cloud для Terraform](https://registry.terraform.io/providers/yandex-cloud/yandex/0.250.0/docs)
