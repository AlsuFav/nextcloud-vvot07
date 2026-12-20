terraform {
  required_version = ">= 1.5, < 2.0"

  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = "0.250.0"
    }
  }
}

variable "folder_id" {
  description = "Каталог с существующей зоной. Передаётся через TF_VAR_folder_id."
  type        = string
  nullable    = false
  validation {
    condition     = length(trimspace(var.folder_id)) > 0
    error_message = "Укажите каталог Yandex Cloud."
  }
}

variable "zone" {
  description = "Зона доступности ВМ и подсети."
  type        = string
  default     = "ru-central1-a"
}

locals {
  folder_id     = var.folder_id
  zone          = var.zone
  dns_zone_name = "vvot07"
  prefix        = "${local.dns_zone_name}-nc"
  domain        = "files.${local.dns_zone_name}.itiscl.ru"
  pub-key       = pathexpand("~/.ssh/id_ed25519.pub")
  subnet_cidr   = "10.77.7.0/24"
}

# Провайдер получает IAM-токен из YC_TOKEN.
provider "yandex" {
  folder_id = local.folder_id
  zone      = local.zone
}

data "yandex_compute_image" "ubuntu" {
  family    = "ubuntu-2404-lts"
  folder_id = "standard-images"
}

data "yandex_dns_zone" "student" {
  name      = local.dns_zone_name
  folder_id = local.folder_id
}

resource "yandex_vpc_network" "network" {
  name = "${local.prefix}-network"
}

resource "yandex_vpc_subnet" "subnet" {
  name           = "${local.prefix}-subnet"
  zone           = local.zone
  network_id     = yandex_vpc_network.network.id
  v4_cidr_blocks = [local.subnet_cidr]
}

resource "yandex_vpc_security_group" "web" {
  name       = "${local.prefix}-sg"
  network_id = yandex_vpc_network.network.id

  ingress {
    description    = "SSH"
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description    = "HTTP"
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_compute_instance" "nextcloud" {
  name        = "${local.prefix}-vm"
  zone        = local.zone
  platform_id = "standard-v3"

  resources {
    cores         = 4
    core_fraction = 100
    memory        = 8
  }

  scheduling_policy {
    preemptible = true
  }

  boot_disk {
    auto_delete = true
    initialize_params {
      name     = "${local.prefix}-disk"
      image_id = data.yandex_compute_image.ubuntu.id
      type     = "network-ssd"
      size     = 20
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.subnet.id
    nat                = true
    security_group_ids = [yandex_vpc_security_group.web.id]
  }

  metadata = {
    ssh-keys = "ubuntu:${trimspace(file(local.pub-key))}"
  }

  # При выходе нового образа той же серии не заменяем уже настроенную ВМ.
  lifecycle {
    ignore_changes = [boot_disk[0].initialize_params[0].image_id]
  }
}

resource "yandex_dns_recordset" "files" {
  zone_id = data.yandex_dns_zone.student.id
  name    = "${local.domain}."
  type    = "A"
  ttl     = 600
  data    = [yandex_compute_instance.nextcloud.network_interface[0].nat_ip_address]

  lifecycle {
    precondition {
      condition     = data.yandex_dns_zone.student.public && data.yandex_dns_zone.student.zone == "${local.dns_zone_name}.itiscl.ru."
      error_message = "Проверьте публичность и домен DNS-зоны в текущем каталоге."
    }
  }
}

output "vm_public_ip" {
  description = "Публичный IPv4 для SSH, Ansible и HTTP."
  value       = yandex_compute_instance.nextcloud.network_interface[0].nat_ip_address
}

output "domain" {
  description = "Имя сайта без завершающей точки."
  value       = local.domain
}
