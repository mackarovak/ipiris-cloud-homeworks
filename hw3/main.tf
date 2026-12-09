terraform {
  required_version = ">= 1.5.0"

  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = "0.140.0"
    }
  }
}

provider "yandex" {
  zone = "ru-central1-d"
}

locals {
  prefix = "ipiris07"
  zone   = "ru-central1-d"
  vm     = "${local.prefix}-docker-engine"
}

data "yandex_compute_image" "coi" {
  family = "container-optimized-image"
}

resource "yandex_vpc_network" "network" {
  name = "${local.prefix}-network"
}

resource "yandex_vpc_subnet" "subnet" {
  name           = "${local.prefix}-subnet"
  zone           = local.zone
  network_id     = yandex_vpc_network.network.id
  v4_cidr_blocks = ["192.168.10.0/24"]
}

resource "yandex_compute_instance" "vm" {
  name        = local.vm
  hostname    = local.vm
  zone        = local.zone
  platform_id = "standard-v3"

  resources {
    cores         = 2
    memory        = 8
    core_fraction = 20
  }

  scheduling_policy {
    preemptible = true
  }

  boot_disk {
    auto_delete = true

    initialize_params {
      name     = "${local.vm}-boot-disk"
      image_id = data.yandex_compute_image.coi.id
      type     = "network-ssd"
      size     = 25
    }
  }

  network_interface {
    subnet_id = yandex_vpc_subnet.subnet.id
    nat       = true
  }

  metadata = {
    ssh-keys = "yc-user:${trimspace(file(pathexpand("~/.ssh/ipiris07-docker-engine.pub")))}"
    docker-compose = file("${path.module}/docker-compose.yaml")
  }
}

output "ssh_command" {
  value = "ssh -i ~/.ssh/ipiris07-docker-engine yc-user@${yandex_compute_instance.vm.network_interface[0].nat_ip_address}"
}

output "web_url" {
  value = "http://${yandex_compute_instance.vm.network_interface[0].nat_ip_address}:8080"
}
