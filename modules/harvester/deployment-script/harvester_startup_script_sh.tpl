#!/bin/bash
# Creating UEFI ipxe file
sudo cp /usr/share/ipxe/ipxe-x86_64.efi /srv/www/harvester/ipxe.efi

# Starting the Virtual Network
sudo virsh net-define /srv/www/harvester/vlan1.xml
sudo virsh net-start vlan1
sudo virsh net-autostart vlan1

# HTTP server configuration
sudo chown nobody:nobody -R /srv/www
sudo systemctl enable --now nginx

# Creation of nested VMs
for i in $(seq 1 ${count}); do
  if [ $i == 1 ]; then
    sudo sed -i "s/${hostname}/${hostname}-$i/g" /srv/www/harvester/create_cloud_config.yaml
    sudo virt-install --name harvester-node-$i --memory ${memory} --vcpus ${cpu} --cpu host-passthrough --disk path=/mnt/datadisk$i/harvester-data.qcow2,size=${harvester_default_disk_size},bus=virtio,format=qcow2 --boot loader=/usr/share/qemu/ovmf-x86_64-code.bin,loader_ro=yes,loader_type=pflash,nvram_template=/usr/share/qemu/ovmf-x86_64-vars.bin --os-type linux --os-variant generic --network bridge=virbr1,model=virtio --graphics vnc,listen=0.0.0.0,password=yourpass,port=$((5900 + i)) --console pty,target_type=serial --pxe --autostart &
    sleep 45
  elif [ $i == 2 ]; then
    sudo sed -i "s/${hostname}/${hostname}-$i/g" /srv/www/harvester/join_cloud_config.yaml
    sudo sed -i "s/create_cloud_config.yaml/join_cloud_config.yaml/g" /srv/www/harvester/default.ipxe
    sudo virt-install --name harvester-node-$i --memory ${memory} --vcpus ${cpu} --cpu host-passthrough --disk path=/mnt/datadisk$i/harvester-data.qcow2,size=${harvester_default_disk_size},bus=virtio,format=qcow2 --boot loader=/usr/share/qemu/ovmf-x86_64-code.bin,loader_ro=yes,loader_type=pflash,nvram_template=/usr/share/qemu/ovmf-x86_64-vars.bin --os-type linux --os-variant generic --network bridge=virbr1,model=virtio --graphics vnc,listen=0.0.0.0,password=yourpass,port=$((5900 + i)) --console pty,target_type=serial --pxe --autostart &
    sleep 45
  else
    sudo cp /srv/www/harvester/join_cloud_config.yaml /srv/www/harvester/join_cloud_config_$((i - 1)).yaml
    if [ ${harvester_witness} == true ]; then sudo sed -i "s/  role: default/  role: witness/" /srv/www/harvester/join_cloud_config_$((i - 1)).yaml; fi
    sudo sed -i "s/  hostname:.*/  hostname: ${hostname}-$i/" /srv/www/harvester/join_cloud_config_$((i - 1)).yaml
    sudo sed -i "s|join_cloud_config[^ ]*\.yaml|join_cloud_config_$((i - 1)).yaml|" /srv/www/harvester/default.ipxe
    sudo virt-install --name harvester-node-$i --memory ${memory} --vcpus ${cpu} --cpu host-passthrough --disk path=/mnt/datadisk$i/harvester-data.qcow2,size=${harvester_default_disk_size},bus=virtio,format=qcow2 --boot loader=/usr/share/qemu/ovmf-x86_64-code.bin,loader_ro=yes,loader_type=pflash,nvram_template=/usr/share/qemu/ovmf-x86_64-vars.bin --os-type linux --os-variant generic --network bridge=virbr1,model=virtio --graphics vnc,listen=0.0.0.0,password=yourpass,port=$((5900 + i)) --console pty,target_type=serial --pxe --autostart &
    sleep 45
  fi
done

# Monitoring nested VM states and restarting them when all are 'shut off'
sudo chmod +x  /usr/local/bin/restart_harvester_vms_script.sh
(sudo crontab -l 2>/dev/null; echo "*/2 * * * * /usr/local/bin/restart_harvester_vms_script.sh") | sudo crontab -

# Expose the Harvester nested VM via the VM's public IP
sudo chmod 755 /etc/systemd/system/socat-proxy.service
sudo systemctl daemon-reload
sudo systemctl enable --now socat-proxy.service

# Wait for the Harvester services to start (max 30 minutes)
deadline=$((SECONDS + 1800))
attempts=0
while [ "$attempts" -lt 15 ]; do
  if [ "$SECONDS" -ge "$deadline" ]; then
    echo "Timed out after 30 minutes waiting for https://${public_ip}/ping. Check the Harvester VM console and the /ping endpoint." >&2
    exit 1
  fi
  ip=${public_ip}
  response=$(curl -k -s --max-time 10 "https://$ip/ping")
  if [ "$response" == "pong" ]; then
    echo "Waiting for https://$ip/ping - response: $response"
    ((attempts++))
  else
    echo "Waiting for https://$ip/ping - response is not 'pong', retrying in 2 seconds..."
  fi
  sleep 2
done

# Keep the previous kubeconfig until the new copy is ready.
(
  kubeconfig=/tmp/rke2.yaml
  tmp_kubeconfig=$(mktemp "$kubeconfig.XXXXXX") || exit 1
  trap 'rm -f -- "$tmp_kubeconfig"' EXIT
  if ! sudo sshpass -p "${password}" ssh -oStrictHostKeyChecking=no -oConnectTimeout=30 "rancher@192.168.122.120" \
    "sudo cat /etc/rancher/rke2/rke2.yaml" > "$tmp_kubeconfig"; then
    echo "Failed to copy the RKE2 kubeconfig from the Harvester VM." >&2
    exit 1
  fi
  if [ ! -s "$tmp_kubeconfig" ]; then
    echo "The Harvester VM returned an empty RKE2 kubeconfig." >&2
    exit 1
  fi
  sed -i "/certificate-authority-data:/c\\    insecure-skip-tls-verify: true" "$tmp_kubeconfig" &&
    mv -fT -- "$tmp_kubeconfig" "$kubeconfig"
) || exit 1

# Creating additional disks if `data_disk_count` variable is > 1
if [ ${data_disk_count} -gt 1 ]; then
  disk_index=$(( ${count} + 1 ))  # Start indexing additional disks after the default disk
  for i in $(seq 1 ${count}); do
    for j in $(seq 1 $((${data_disk_count} - 1))); do
      # Create a new raw disk for each additional disk
      disk_path="/mnt/datadisk$disk_index/harvester-data.raw"
      sudo qemu-img create -f raw "$disk_path" ${harvester_default_disk_size}G

      # Generate a unique WWN for each disk
      wwn="0x5000c50015$(date +%N | sha512sum | head -c 6)"
      target_letter=$(echo $((disk_index + 1)) | awk '{printf "%c", 96 + $1}')
      target_dev="sd$target_letter"

      # Generate XML to attach the disk with unique WWN
      xml_file="/tmp/disk-$i-$j.xml"
      cat > "$xml_file" <<EOF
<disk type='file' device='disk'>
  <driver name='qemu' type='raw'/>
  <source file='$disk_path'/>
  <target dev='$target_dev' bus='scsi'/>
  <wwn>$wwn</wwn>
</disk>
EOF

      # Attach the disk to the VM live
      sudo virsh attach-device harvester-node-$i --file "$xml_file" --live
      disk_index=$((disk_index + 1))
    done
  done
fi

# Restrict internet access to Harvester nodes when harvester_airgapped variable is true
if [ ${harvester_airgapped} == true ]; then
  sudo bash -c 'cat << "EOF" > /etc/nftables.conf
#!/usr/sbin/nft -f
# =====================================
# nftables rules
# =====================================
flush table ip libvirt_network
table ip libvirt_network {
    # ----------------------------
    # Forward Chain Principal
    # ----------------------------
    chain forward {
        type filter hook forward priority filter; policy drop;
        jump guest_cross
        jump guest_input
        jump guest_output
    }
    # ----------------------------
    # VMs communication (Intra-Subnet e Inter-Subnet)
    # ----------------------------
    chain guest_cross {
        # accepting all the traffic between Harvester subnets 192.168.0.0/16
        ip saddr 192.168.0.0/16 ip daddr 192.168.0.0/16 accept
    }
    # ----------------------------
    # Communication with Host Gateway (Gateway is the first IP of each Subnet)
    # ----------------------------
    chain guest_input {
        ip daddr 192.168.0.0/16 accept
    }
    # ----------------------------
    # Allowing communication with VMs and blocking the rest
    # ----------------------------
    chain guest_output {
        # allowing Traffic in subnet
        ip saddr 192.168.0.0/16 accept
        # blocking internet access
        reject
    }
    # ----------------------------
    # NAT: not enabled
    # ----------------------------
    chain guest_nat {
        type nat hook postrouting priority srcnat; policy accept
        # no NAT → impossible to access internet
    }
}
EOF'
  sudo nft -f /etc/nftables.conf || true
fi
