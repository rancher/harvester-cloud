locals {
  private_ssh_key_path = var.ssh_private_key_path == null ? "${path.cwd}/${var.prefix}-ssh_private_key.pem" : var.ssh_private_key_path
  public_ssh_key_path  = var.ssh_public_key_path == null ? "${path.cwd}/${var.prefix}-ssh_public_key.pem" : var.ssh_public_key_path
  tcp_ports            = ["2379", "2380", "2381", "10010", "2112", "30000-32767", "3260", "5900", "6080", "6444", "8181", "8443", "8444", "9091", "9099", "9345", "9796", "10245", "10246-10249", "10250", "10251", "10252", "10256", "10257", "10258", "10259"]
  udp_ports            = ["68", "8472"]
  instance_count       = 1
  instance_os_type     = "opensuse"
  ssh_username         = local.instance_os_type
  certified_image_name = "opensuse-leap-16-0-harv-cloud-image.x86_64.qcow2.bz2"
  certified_image_url  = "https://github.com/rancher/harvester-cloud/releases/download/latest/${local.certified_image_name}"
  certified_image_sum  = "5cc036be8be94c5d6c0034e3444b61498fc82b827bda2369e462ad13ff2d255d4acfb17af24ebfcf1ac8d3450e7fe3074476932e085cee7323572dac6366e57a"
  common_tags = [
    "workload:harvester",
    "managed-by:terraform",
    "user:${var.prefix}"
  ]
}

resource "tls_private_key" "ssh_private_key" {
  count     = var.create_ssh_key_pair ? 1 : 0
  algorithm = "ED25519"
}

resource "local_file" "private_key_pem" {
  count           = var.create_ssh_key_pair ? 1 : 0
  filename        = local.private_ssh_key_path
  content         = tls_private_key.ssh_private_key[0].private_key_openssh
  file_permission = "0600"
}

resource "local_file" "public_key_pem" {
  count           = var.create_ssh_key_pair ? 1 : 0
  filename        = local.public_ssh_key_path
  content         = tls_private_key.ssh_private_key[0].public_key_openssh
  file_permission = "0600"
}

resource "digitalocean_ssh_key" "do_pub_created_ssh" {
  name       = "${var.prefix}-pub"
  public_key = var.create_ssh_key_pair ? tls_private_key.ssh_private_key[0].public_key_openssh : file(local.public_ssh_key_path)
}

resource "digitalocean_volume" "data_disk" {
  count  = var.data_disk_count
  name   = "${var.prefix}-data-disk-${count.index + 1}"
  size   = var.data_disk_size
  region = var.region
  tags   = local.common_tags
}

resource "digitalocean_volume_attachment" "data_disk_attachment" {
  count      = var.data_disk_count
  volume_id  = digitalocean_volume.data_disk[count.index].id
  droplet_id = digitalocean_droplet.nodes[0].id
}

resource "null_resource" "download_image" {
  provisioner "local-exec" {
    command = <<-EOT
      set -e
      FILE="${path.cwd}/${local.certified_image_name}"
      EXPECTED_SUM="${local.certified_image_sum}"
      if [ -f "$FILE" ]; then
        echo "File already exists, verifying SHA512..."
        ACTUAL_SUM=$(sha512sum "$FILE" | awk '{print $1}')
        if [ "$ACTUAL_SUM" = "$EXPECTED_SUM" ]; then
          echo "Checksum matches, skipping download"
          exit 0
        else
          echo "Checksum mismatch, re-downloading file"
          rm -f "$FILE"
        fi
      fi
      echo "Downloading certified VHD..."
      curl -L -o "$FILE" "${local.certified_image_url}"
      echo "Verifying SHA512..."
      ACTUAL_SUM=$(sha512sum "$FILE" | awk '{print $1}')
      if [ "$ACTUAL_SUM" != "$EXPECTED_SUM" ]; then
        echo "ERROR: SHA512 checksum mismatch!"
        exit 1
      fi
      echo "SHA512 checksum OK!"
      rm -f "$FILE"
    EOT
  }
}

resource "digitalocean_custom_image" "upload_certified_image" {
  depends_on   = [null_resource.download_image]
  name         = "${var.prefix}-opensuse-certified-img"
  url          = local.certified_image_url
  regions      = [var.region]
  distribution = "openSUSE"
}

resource "digitalocean_droplet" "nodes" {
  count      = local.instance_count
  depends_on = [digitalocean_custom_image.upload_certified_image]
  name       = "node-${var.prefix}-${count.index + 1}"
  tags       = local.common_tags
  region     = var.region
  size       = var.instance_type
  image      = digitalocean_custom_image.upload_certified_image.id
  ssh_keys   = [digitalocean_ssh_key.do_pub_created_ssh.id]
}

resource "digitalocean_firewall" "harvester_firewall" {
  name        = "${var.prefix}-allow-cluster-plane"
  droplet_ids = [digitalocean_droplet.nodes[0].id]
  # Management plane
  inbound_rule {
    protocol         = "tcp"
    port_range       = "22"
    source_addresses = var.public_ip_source_addresses
  }
  inbound_rule {
    protocol         = "tcp"
    port_range       = "443"
    source_addresses = var.public_ip_source_addresses
  }
  inbound_rule {
    protocol         = "tcp"
    port_range       = "6443"
    source_addresses = var.public_ip_source_addresses
  }
  inbound_rule {
    protocol         = "tcp"
    port_range       = "6080"
    source_addresses = var.public_ip_source_addresses
  }
  # Cluster plane TCP
  dynamic "inbound_rule" {
    for_each = toset(local.tcp_ports)
    content {
      protocol         = "tcp"
      port_range       = inbound_rule.value
      source_addresses = ["0.0.0.0/0", "::/0"]
    }
  }
  # Cluster plane UDP
  dynamic "inbound_rule" {
    for_each = toset(local.udp_ports)
    content {
      protocol         = "udp"
      port_range       = inbound_rule.value
      source_addresses = ["0.0.0.0/0", "::/0"]
    }
  }
  # Outbound
  outbound_rule {
    protocol              = "tcp"
    port_range            = "all"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
  outbound_rule {
    protocol              = "udp"
    port_range            = "all"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
}

resource "null_resource" "startup_configuration" {
  count = var.startup_script == null ? 0 : 1
  connection {
    type        = "ssh"
    host        = digitalocean_droplet.nodes[0].ipv4_address
    user        = local.ssh_username
    timeout     = "5m"
    private_key = var.create_ssh_key_pair ? tls_private_key.ssh_private_key[0].private_key_openssh : file(local.private_ssh_key_path)
  }
  provisioner "file" {
    source      = var.startup_script
    destination = "/tmp/startup_script.sh"
  }
  provisioner "remote-exec" {
    inline = [
      "echo 'Executing the OpenSUSE startup_script...'",
      "sudo chmod +x /tmp/startup_script.sh > /dev/null 2>&1",
      "sudo bash /tmp/startup_script.sh > /dev/null 2>&1"
    ]
  }
}
