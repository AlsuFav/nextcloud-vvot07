# Контрольная работа № 2. Развёртывание Nextcloud в Yandex Cloud

Terraform создаёт сеть, подсеть, группу безопасности, виртуальную машину и A-запись в существующей зоне `vvot07.itiscl.ru`. Ansible устанавливает на Ubuntu 24.04 Apache 2.4, PHP 8.3, PostgreSQL 16 и [Nextcloud 30.0.17](https://download.nextcloud.com/server/releases/nextcloud-30.0.17.tar.bz2).

Во время проверки Nextcloud открывался по адресу `http://files.vvot07.itiscl.ru/` и по публичному IP машины. После записи я удалила все пять ресурсов командой `terraform destroy`.

## Подготовка

Для запуска нужны Terraform (>= 1.5, < 2.0), настроенный `yc`, Python 3.12–3.14 и SSH-ключ. В `main.tf` указаны путь к публичному ключу `~/.ssh/id_ed25519.pub`, имя DNS-зоны `vvot07` и подсеть `10.77.7.0/24`.

Все команды выполняются из корня проекта.

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install ansible-core==2.20.12
ansible-galaxy collection install -r requirements.yml
terraform init
terraform validate
```

В `main.tf` по умолчанию указана зона `ru-central1-a`. При первом запуске в ней не хватило квоты на 4 vCPU, поэтому для ВМ и подсети я выбрала `ru-central1-d` через переменную `TF_VAR_zone`.

```bash
export TF_VAR_zone=ru-central1-d
export TF_VAR_folder_id="$(yc config get folder-id)"
export YC_TOKEN="$(yc iam create-token)"
export NC_DB_PASSWORD="$(openssl rand -hex 24)"
export NC_ADMIN_PASSWORD="$(openssl rand -hex 24)"
```

Пароли генерируются один раз для новой ВМ. Остальные команды выполняются в той же вкладке терминала.

## Запуск

```bash
terraform apply
terraform output vm_public_ip
bash inventory.sh
ansible-playbook playbook.yml
```

Скрипт `inventory.sh` берёт IP и домен из вывода Terraform и записывает их в `inventory.ini`. При установке Ansible запускает `occ maintenance:install` от имени `www-data`. Для входа используется логин `admin` и пароль из `NC_ADMIN_PASSWORD`.

Код Nextcloud находится в `/var/www/nextcloud`, а файлы пользователей хранятся отдельно в `/var/www/nextcloud-data`.

## Проверка

```bash
IP="$(terraform output -raw vm_public_ip)"
dig +short files.vvot07.itiscl.ru
yc dns zone list-records vvot07
curl -sI http://files.vvot07.itiscl.ru/
curl -sI "http://$IP/"
curl -fsS http://files.vvot07.itiscl.ru/status.php
```

Адрес из `dig` совпал с IP виртуальной машины. По обоим адресам Apache вернул `302 Found` с переходом на `/index.php/login` по HTTP.

Для проверки каталогов, активной конфигурации Apache и базы данных я использовала `verify.yml`.

```bash
ansible-playbook verify.yml --tags files
ansible-playbook verify.yml --tags apache
ansible-playbook verify.yml --tags db
```

В базе `nextcloud` на PostgreSQL 16.16 было 125 таблиц с префиксом `oc_`. Запрос к `oc_users` подтвердил наличие пользователя `admin`.

При повторном запуске `terraform apply` вывел `No changes`. Ansible пропустил установку, поскольку `config/config.php` уже существовал. Второй запуск `ansible-playbook playbook.yml` завершился без изменений и ошибок.

```text
ok=17  changed=0  unreachable=0  failed=0  skipped=4  rescued=0  ignored=0
```

## Удаление ресурсов

```bash
terraform destroy
terraform state list
yc dns zone list-records vvot07
```

После удаления `terraform state list` не вывел ни одной строки. В зоне `vvot07` остались прежние записи, а запись `files` была удалена.
