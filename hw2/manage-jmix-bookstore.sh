#!/usr/bin/env bash
set -Eeuo pipefail

trap 'echo "Ошибка в строке $LINENO" >&2' ERR

PREFIX="ipiris07"
NETWORK="$PREFIX-network"
SUBNET="$PREFIX-subnet"
VM="$PREFIX-docker-engine"
DISK="$VM-boot-disk"
ZONE="ru-central1-d"
KEY="$HOME/.ssh/$VM"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

find_resource() {
    local name="$1"
    shift
    yc "$@" list --format json |
        jq -r --arg name "$name" \
        '.[] | select(.name == $name) | .id'
}

check_keys() {
    local missing=0
    for file in "$KEY" "$KEY.pub"; do
        if [[ ! -f "$file" ]]; then
            echo "Отсутствует файл: $file" >&2
            missing=1
        fi
    done
    return "$missing"
}

create() {
    check_keys
    local id

    id=$(find_resource "$NETWORK" vpc network)
    if [[ -z "$id" ]]; then
        yc vpc network create --name "$NETWORK"
        echo "Сеть создана: $NETWORK"
    else
        echo "Сеть уже существует: $NETWORK"
    fi

    id=$(find_resource "$SUBNET" vpc subnet)
    if [[ -z "$id" ]]; then
        yc vpc subnet create \
            --name "$SUBNET" \
            --network-name "$NETWORK" \
            --zone "$ZONE" \
            --range 192.168.10.0/24
        echo "Подсеть создана: $SUBNET"
    else
        echo "Подсеть уже существует: $SUBNET"
    fi

    id=$(find_resource "$VM" compute instance)
    if [[ -z "$id" ]]; then
        local disk_id
        local boot_args

        disk_id=$(find_resource "$DISK" compute disk)

        if [[ -z "$disk_id" ]]; then
            boot_args=(--create-boot-disk "name=$DISK,size=25,type=network-ssd,auto-delete=true")
        else
            boot_args=(--use-boot-disk "disk-id=$disk_id,auto-delete=true")
        fi

        yc compute instance create-with-container \
            --name "$VM" \
            --hostname "$VM" \
            --zone "$ZONE" \
            --platform standard-v3 \
            --cores 2 \
            --core-fraction 20 \
            --memory 8 \
            --preemptible \
            "${boot_args[@]}" \
            --network-interface "subnet-name=$SUBNET,nat-ip-version=ipv4" \
            --ssh-key "$KEY.pub" \
            --docker-compose-file "$SCRIPT_DIR/docker-compose.yaml"

        echo "ВМ создана: $VM"
    else
        echo "ВМ уже существует: $VM"
    fi

    local ip
    ip=$(yc compute instance get "$VM" --format json |
        jq -er '.network_interfaces[0].primary_v4_address.one_to_one_nat.address')

    echo "ssh -i ~/.ssh/$VM yc-user@$ip"
    echo "http://$ip:8080"
}

delete_resource() {
    local name="$1"
    shift
    local id
    id=$(find_resource "$name" "$@")

    if [[ -n "$id" ]]; then
        yc "$@" delete --id "$id"
        echo "Удалено: $name"
    else
        echo "Ресурс отсутствует: $name"
    fi
}

delete() {
    delete_resource "$VM" compute instance
    delete_resource "$DISK" compute disk
    delete_resource "$SUBNET" vpc subnet
    delete_resource "$NETWORK" vpc network
}

if [[ $# -ne 1 ]]; then
    echo "Использование: $0 {create|delete}" >&2
    exit 1
fi

case "$1" in
    create) create ;;
    delete) delete ;;
    *)
        echo "Использование: $0 {create|delete}" >&2
        exit 1
        ;;
esac
