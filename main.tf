##########################################
# common
##########################################
locals {
    hosts_ips = toset(
        [
            "${var.master_node_internal_ip_address}",
            "${var.worker_node_internal_ip_address}"
        ])

    # Kubernetes Temp Directory
    kubernetes_tmp_dir = "/root/kubernetes_tmp"

    ipmi_node_wait_power_off_seconds = "10"
    node_connection_check_retry_counts = "100"
    node_connection_check_retry_interval_seconds = "3"

    network_reconfigure_wait_time_seconds = "10"

    iscsi_server_ip_address = toset(
        [
            "${var.iscsi_server_ip_address}",
        ])
    dhcp_server_ip_address = toset(
        [
            "${var.dhcp_server_ip_address}",
        ])
    dhcp_tftp_server_ip_address = toset(
        [
            "${var.dhcp_tftp_server_ip_address}",
        ])

    dhcp_pxe_file_path_master = "/${var.dhcp_pxe_target_folder_name}/master/pxelinux.0"
    dhcp_pxe_config_file_path_master = "${var.dhcp_tftp_server_exported_folder_location}/${var.dhcp_pxe_target_folder_name}/master/pxelinux.cfg/default"
    dhcp_pxe_file_path_worker = "/${var.dhcp_pxe_target_folder_name}/worker/pxelinux.0"
    dhcp_pxe_config_file_path_worker = "${var.dhcp_tftp_server_exported_folder_location}/${var.dhcp_pxe_target_folder_name}/worker/pxelinux.cfg/default"

    pods_running_check_retry_counts = "300"
    pods_running_check_retry_interval_seconds = "1"
}

##########################################
# iSCSI
##########################################
resource "null_resource" "iscsi_clone_zfs_volumes" {
    for_each = {for key, val in local.iscsi_server_ip_address:
               key => val if var.enable_infra_configuration == true}

    connection {
        type     = "ssh"
        user     = "root"
        password = var.iscsi_server_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "zfs clone ${var.iscsi_os_volume_snapshot_name_master_node} ${var.iscsi_os_volume_clone_name_master_node}",
            "STATUS=`echo $?`",
            "if [ $STATUS != \"0\" ]; then",
            "  echo \"Failed to clone master node's os volume!\"",
            "  exit 1",
            "fi",
            "zfs clone ${var.iscsi_os_volume_snapshot_name_worker_node} ${var.iscsi_os_volume_clone_name_worker_node}",
            "STATUS=`echo $?`",
            "if [ $STATUS != \"0\" ]; then",
            "  echo \"Failed to clone worker node's os volume!\"",
            "  exit 1",
            "fi"
        ]
    }
}

resource "null_resource" "iscsi_configure_ctld" {
    depends_on = [
        null_resource.iscsi_clone_zfs_volumes
    ]

    for_each = {for key, val in local.iscsi_server_ip_address:
               key => val if var.enable_infra_configuration == true}

    connection {
        type     = "ssh"
        user     = "root"
        password = var.iscsi_server_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "PORTAL_GROUP_DEFINE=\"portal-group pg0 { discovery-auth-group no-authentication listen 0.0.0.0 listen [::] }\"",
            "PORTAL_GROUP_DEFINED=\"1\"",
            "PORTAL_GROUP=`cat /etc/ctl.conf | grep -i portal-group | grep -i listen | awk '{print $2}'`",
            "STATUS=`echo $?`",
            "if [ $STATUS != \"0\" ]; then",
            "  PORTAL_GROUP_DEFINED=\"0\"",
            "fi",
            "sed -i '' '/#### Kubernetes Auto Installation Start ####/,/#### Kubernetes Auto Installation End ####/d' /etc/ctl.conf",
            "echo \"#### Kubernetes Auto Installation Start ####\" >> /etc/ctl.conf",
            "if [ $PORTAL_GROUP_DEFINED = \"0\" ]; then",
            "  echo $PORTAL_GROUP_DEFINED >> /etc/ctl.conf",
            "  PORTAL_GROUP=\"pg0\"",
            "fi",
            "echo -n 'target ${var.iscsi_os_volume_target_name_master_node} {",
            "    auth-group no-authentication",
            "    portal-group '\"$PORTAL_GROUP\"'",
            "    lun 0 {",
            "        path /dev/zvol/${var.iscsi_os_volume_clone_name_master_node}",
            "        size ${var.iscsi_os_volume_size_master_node}",
            "    }",
            "}",
            "' >> /etc/ctl.conf",
            "echo -n 'target ${var.iscsi_os_volume_target_name_worker_node} {",
            "    auth-group no-authentication",
            "    portal-group '\"$PORTAL_GROUP\"'",
            "    lun 0 {",
            "        path /dev/zvol/${var.iscsi_os_volume_clone_name_worker_node}",
            "        size ${var.iscsi_os_volume_size_worker_node}",
            "    }",
            "}",
            "' >> /etc/ctl.conf",
            "echo \"#### Kubernetes Auto Installation End ####\" >> /etc/ctl.conf",
            "service ctld status | grep -i running",
            "STATUS=`echo $?`",
            "if [ $STATUS != \"0\" ]; then",
            "  service ctld start",
            "  STATUS=`echo $?`",
            "  if [ $STATUS != \"0\" ]; then",
            "    echo \"Failed to start ctld!\"",
            "    return 1",
            "  fi",
            "fi",
            "service ctld reload",
            "STATUS=`echo $?`",
            "if [ $STATUS != \"0\" ]; then",
            "  echo \"Failed to reload ctld!\"",
            "  return 1",
            "fi"
        ]
    }
}

##########################################
# DHCPD
##########################################
resource "null_resource" "dhcpd_check_isc_dhcp_server_installed" {
    depends_on = [
        null_resource.iscsi_configure_ctld
    ]

    for_each = {for key, val in local.dhcp_server_ip_address:
               key => val if var.enable_infra_configuration == true}

    connection {
        type     = "ssh"
        user     = "root"
        password = var.dhcp_server_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "dpkg -S isc-dhcp-server",
            "STATUS=`echo $?`",
            "if [ $STATUS != \"0\" ]; then",
            "  echo \"isc-dhcp-server package not found from the DHCP server!\"",
            "  return 1",
            "fi"
        ]
    }
}

resource "null_resource" "dhcpd_create_temp_folder" {
    depends_on = [
        null_resource.dhcpd_check_isc_dhcp_server_installed
    ]

    for_each = {for key, val in local.dhcp_server_ip_address:
               key => val if var.enable_infra_configuration == true}

    connection {
        type     = "ssh"
        user     = "root"
        password = var.dhcp_server_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "mkdir -p ${local.kubernetes_tmp_dir}/"
        ]
    }
}

resource "null_resource" "dhcpd_set_config" {
    depends_on = [
        null_resource.dhcpd_create_temp_folder
    ]

    for_each = {for key, val in local.dhcp_server_ip_address:
               key => val if var.enable_infra_configuration == true}

    connection {
        type     = "ssh"
        user     = "root"
        password = var.dhcp_server_ssh_root_password
        host     = each.key
    }

    provisioner "file" {
        source      = "${path.root}/utils"
        destination = "${local.kubernetes_tmp_dir}/"
    }

    provisioner "file" {
        source      = "${path.root}/dhcpd/subnet.tpl"
        destination = "/etc/dhcp/kubernetes_dhcpd_config.conf"
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "KUBERNETES_DHCPD_CONFIG_FILE=\"/etc/dhcp/kubernetes_dhcpd_config.conf\"",
            "sed -i '/kubernetes_dhcpd_config/d' /etc/dhcp/dhcpd.conf",
            "echo \"include \\\"$KUBERNETES_DHCPD_CONFIG_FILE\\\";\" >> /etc/dhcp/dhcpd.conf",
            ". ${local.kubernetes_tmp_dir}/utils/ip_util",
            "NETWORK_IP=`get_network_address ${var.master_node_internal_ip_address} ${var.master_node_internal_ip_address_prefix_length}`",
            "NETMASK=`cidr2mask ${var.master_node_internal_ip_address_prefix_length}`",
            "sed -i 's@DHCPD_SUBNET@'\"$NETWORK_IP\"'@g' $KUBERNETES_DHCPD_CONFIG_FILE",
            "sed -i 's@DHCPD_NETMASK@'\"$NETMASK\"'@g' $KUBERNETES_DHCPD_CONFIG_FILE",
            "sed -i 's@DHCPD_DEFAULT_GATEWAY@'\"${var.dhcp_nodes_internal_gateway_ip_address}\"'@g' $KUBERNETES_DHCPD_CONFIG_FILE",
            "sed -i 's@DHCPD_TFTP_SERVER_ADDRESS@'\"${var.dhcp_tftp_server_ip_address}\"'@g' $KUBERNETES_DHCPD_CONFIG_FILE",
            "sed -i 's@DHCPD_MASTER_MAC_ADDRESS@'\"${var.dhcp_mac_address_master_node}\"'@g' $KUBERNETES_DHCPD_CONFIG_FILE",
            "sed -i 's@DHCPD_MASTER_INTERNAL_IP@'\"${var.master_node_internal_ip_address}\"'@g' $KUBERNETES_DHCPD_CONFIG_FILE",
            "sed -i 's@DHCPD_PXE_PATH_MASTER@'\"${local.dhcp_pxe_file_path_master}\"'@g' $KUBERNETES_DHCPD_CONFIG_FILE",
            "sed -i 's@DHCPD_WORKER_MAC_ADDRESS@'\"${var.dhcp_mac_address_worker_node}\"'@g' $KUBERNETES_DHCPD_CONFIG_FILE",
            "sed -i 's@DHCPD_WORKER_INTERNAL_IP@'\"${var.worker_node_internal_ip_address}\"'@g' $KUBERNETES_DHCPD_CONFIG_FILE",
            "sed -i 's@DHCPD_PXE_PATH_WORKER@'\"${local.dhcp_pxe_file_path_worker}\"'@g' $KUBERNETES_DHCPD_CONFIG_FILE",
            "service isc-dhcp-server restart"
        ]
    }
}

resource "null_resource" "dhcpd_tftp_server_create_pxe_folder" {
    depends_on = [
        null_resource.dhcpd_set_config
    ]

    for_each = {for key, val in local.dhcp_tftp_server_ip_address:
               key => val if var.enable_infra_configuration == true}

    connection {
        type     = "ssh"
        user     = "root"
        password = var.dhcp_tftp_server_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "rm -rf ${var.dhcp_tftp_server_exported_folder_location}/${var.dhcp_pxe_target_folder_name}",
            "mkdir -p ${var.dhcp_tftp_server_exported_folder_location}/${var.dhcp_pxe_target_folder_name}"
        ]
    }
}

resource "null_resource" "dhcpd_tftp_server_copy_pxe_files" {
    depends_on = [
        null_resource.dhcpd_tftp_server_create_pxe_folder
    ]

    for_each = {for key, val in local.dhcp_tftp_server_ip_address:
               key => val if var.enable_infra_configuration == true}

    connection {
        type     = "ssh"
        user     = "root"
        password = var.dhcp_tftp_server_ssh_root_password
        host     = each.key
    }

    provisioner "file" {
        source      = "${path.root}/pxe/pxe_files.tar.xz"
        destination = "${var.dhcp_tftp_server_exported_folder_location}/${var.dhcp_pxe_target_folder_name}/pxe_files.tar.xz"
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "tar xvf ${var.dhcp_tftp_server_exported_folder_location}/${var.dhcp_pxe_target_folder_name}/pxe_files.tar.xz -C ${var.dhcp_tftp_server_exported_folder_location}/${var.dhcp_pxe_target_folder_name}/",
            "chmod -R 755 ${var.dhcp_tftp_server_exported_folder_location}/${var.dhcp_pxe_target_folder_name}/"
        ]
    }
}

resource "null_resource" "dhcpd_tftp_server_create_pxe_config_master_node" {
    depends_on = [
        null_resource.dhcpd_tftp_server_copy_pxe_files
    ]

    for_each = {for key, val in local.dhcp_tftp_server_ip_address:
               key => val if var.enable_infra_configuration == true}

    connection {
        type     = "ssh"
        user     = "root"
        password = var.dhcp_tftp_server_ssh_root_password
        host     = each.key
    }

    provisioner "file" {
        source      = "${path.root}/pxe/default"
        destination = "${local.dhcp_pxe_config_file_path_master}"
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "PXE_CONFIG_FILE_MASTER=\"${local.dhcp_pxe_config_file_path_master}\"",
            "sed -i '' 's/KUBERNETES_AUTO_INSTALL_ISCSI_TARGET_NAME/'\"${var.iscsi_os_volume_target_name_master_node}\"'/g' $PXE_CONFIG_FILE_MASTER",
            "sed -i '' 's/KUBERNETES_AUTO_INSTALL_ISCSI_TARGET_IP/'\"${var.iscsi_server_ip_address}\"'/g' $PXE_CONFIG_FILE_MASTER",
            "sed -i '' 's/KUBERNETES_AUTO_INSTALL_ISCSI_OS_VOLUME_ROOT_UUID/'\"${var.iscsi_os_volume_root_uuid_master_node}\"'/g' $PXE_CONFIG_FILE_MASTER"
        ]
    }
}

resource "null_resource" "dhcpd_tftp_server_create_pxe_config_worker_node" {
    depends_on = [
        null_resource.dhcpd_tftp_server_create_pxe_config_master_node
    ]

    for_each = {for key, val in local.dhcp_tftp_server_ip_address:
               key => val if var.enable_infra_configuration == true}

    connection {
        type     = "ssh"
        user     = "root"
        password = var.dhcp_tftp_server_ssh_root_password
        host     = each.key
    }

    provisioner "file" {
        source      = "${path.root}/pxe/default"
        destination = "${local.dhcp_pxe_config_file_path_worker}"
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "PXE_CONFIG_FILE_WORKER=\"${local.dhcp_pxe_config_file_path_worker}\"",
            "sed -i '' 's/KUBERNETES_AUTO_INSTALL_ISCSI_TARGET_NAME/'\"${var.iscsi_os_volume_target_name_worker_node}\"'/g' $PXE_CONFIG_FILE_WORKER",
            "sed -i '' 's/KUBERNETES_AUTO_INSTALL_ISCSI_TARGET_IP/'\"${var.iscsi_server_ip_address}\"'/g' $PXE_CONFIG_FILE_WORKER",
            "sed -i '' 's/KUBERNETES_AUTO_INSTALL_ISCSI_OS_VOLUME_ROOT_UUID/'\"${var.iscsi_os_volume_root_uuid_worker_node}\"'/g' $PXE_CONFIG_FILE_WORKER"
        ]
    }
}

##########################################
# IPMI
##########################################
resource "null_resource" "ipmi_install_ipmitool" {
    depends_on = [
        null_resource.dhcpd_tftp_server_create_pxe_config_worker_node
    ]

    provisioner "local-exec" {
        command = <<-EOT
        /bin/bash -c '
        ENABLE_INFRA_CONFIGURATION=`echo "${var.enable_infra_configuration}" | tr '[:upper:]' '[:lower:]'`
        if [ "$ENABLE_INFRA_CONFIGURATION" = "false" ]; then
          exit 0
        fi
        IS_UBUNTU=`lsb_release -i | grep -i "ubuntu" > /dev/null 2>&1 ; echo $?`
        if [ $IS_UBUNTU = "0" ]; then
          apt install -y ipmitool
        else
          yum install -y ipmitool
        fi
        '
        EOT
  }
}

resource "null_resource" "ipmi_master_node_off" {
    depends_on = [
        null_resource.ipmi_install_ipmitool
    ]

    provisioner "local-exec" {
        command = <<-EOT
        /bin/bash -c '
        ENABLE_INFRA_CONFIGURATION=`echo "${var.enable_infra_configuration}" | tr '[:upper:]' '[:lower:]'`
        if [ "$ENABLE_INFRA_CONFIGURATION" = "false" ]; then
          exit 0
        fi
        ipmitool -A PASSWORD -U ${var.ipmi_user_name_master_node} -P ${var.ipmi_user_password_master_node} -I lan -H ${var.ipmi_ip_address_master_node} power off > /dev/null 2>&1
        sleep ${local.ipmi_node_wait_power_off_seconds}
        '
        EOT
  }
}

resource "null_resource" "ipmi_worker_node_off" {
    depends_on = [
        null_resource.ipmi_install_ipmitool
    ]

    provisioner "local-exec" {
        command = <<-EOT
        /bin/bash -c '
        ENABLE_INFRA_CONFIGURATION=`echo "${var.enable_infra_configuration}" | tr '[:upper:]' '[:lower:]'`
        if [ "$ENABLE_INFRA_CONFIGURATION" = "false" ]; then
          exit 0
        fi
        ipmitool -A PASSWORD -U ${var.ipmi_user_name_worker_node} -P ${var.ipmi_user_password_worker_node} -I lan -H ${var.ipmi_ip_address_worker_node} power off > /dev/null 2>&1
        sleep ${local.ipmi_node_wait_power_off_seconds}
        '
        EOT
  }
}

resource "null_resource" "ipmi_master_node_set_bootdev_pxe" {
    depends_on = [
        null_resource.ipmi_master_node_off
    ]

    provisioner "local-exec" {
        command = <<-EOT
        /bin/bash -c '
        ENABLE_INFRA_CONFIGURATION=`echo "${var.enable_infra_configuration}" | tr '[:upper:]' '[:lower:]'`
        if [ "$ENABLE_INFRA_CONFIGURATION" = "false" ]; then
          exit 0
        fi
        ipmitool -A PASSWORD -U ${var.ipmi_user_name_master_node} -P ${var.ipmi_user_password_master_node} -I lan -H ${var.ipmi_ip_address_master_node} chassis bootparam set bootflag force_pxe
        '
        EOT
  }
}

resource "null_resource" "ipmi_worker_node_set_bootdev_pxe" {
    depends_on = [
        null_resource.ipmi_worker_node_off
    ]

    provisioner "local-exec" {
        command = <<-EOT
        /bin/bash -c '
        ENABLE_INFRA_CONFIGURATION=`echo "${var.enable_infra_configuration}" | tr '[:upper:]' '[:lower:]'`
        if [ "$ENABLE_INFRA_CONFIGURATION" = "false" ]; then
          exit 0
        fi
        ipmitool -A PASSWORD -U ${var.ipmi_user_name_worker_node} -P ${var.ipmi_user_password_worker_node} -I lan -H ${var.ipmi_ip_address_worker_node} chassis bootparam set bootflag force_pxe 
        '
        EOT
  }
}

resource "null_resource" "ipmi_master_node_on" {
    depends_on = [
        null_resource.ipmi_worker_node_set_bootdev_pxe
    ]

    provisioner "local-exec" {
        command = <<-EOT
        /bin/bash -c '
        ENABLE_INFRA_CONFIGURATION=`echo "${var.enable_infra_configuration}" | tr '[:upper:]' '[:lower:]'`
        if [ "$ENABLE_INFRA_CONFIGURATION" = "false" ]; then
          exit 0
        fi
        ipmitool -A PASSWORD -U ${var.ipmi_user_name_master_node} -P ${var.ipmi_user_password_master_node} -I lan -H ${var.ipmi_ip_address_master_node} power on
        '
        EOT
  }
}

resource "null_resource" "ipmi_worker_node_on" {
    depends_on = [
        null_resource.ipmi_worker_node_set_bootdev_pxe
    ]

    provisioner "local-exec" {
        command = <<-EOT
        /bin/bash -c '
        ENABLE_INFRA_CONFIGURATION=`echo "${var.enable_infra_configuration}" | tr '[:upper:]' '[:lower:]'`
        if [ "$ENABLE_INFRA_CONFIGURATION" = "false" ]; then
          exit 0
        fi
        ipmitool -A PASSWORD -U ${var.ipmi_user_name_worker_node} -P ${var.ipmi_user_password_worker_node} -I lan -H ${var.ipmi_ip_address_worker_node} power on
        '
        EOT
  }
}

resource "null_resource" "ipmi_install_telnet" {
    depends_on = [
        null_resource.ipmi_master_node_on,
        null_resource.ipmi_worker_node_on
    ]

    provisioner "local-exec" {
        command = <<-EOT
        /bin/bash -c '
        IS_UBUNTU=`lsb_release -i | grep -i "ubuntu" > /dev/null 2>&1 ; echo $?`
        if [ $IS_UBUNTU = "0" ]; then
          apt install -y telnet
        else
          yum install -y telnet
        fi
        '
        EOT
  }
}

resource "null_resource" "ipmi_wait_master_node" {
    depends_on = [
        null_resource.ipmi_install_telnet
    ]

    provisioner "local-exec" {
        command = <<-EOT
        /bin/bash -c '
        echo "[*] Waiting for SSH connection of master node..."
        cnt=0
        while :
        do
           cnt=`expr $cnt + 1`
           echo -e "\x1dclose\x0d" | telnet ${var.master_node_internal_ip_address} 22
           MASTER_NODE_CONNECTION_STATUS=`echo $?`
           if [ "$MASTER_NODE_CONNECTION_STATUS" = "0" ]; then
              break
           fi
           if [ "$cnt" = "${local.node_connection_check_retry_counts}" ]; then
              echo "Failed to connect to master node!"
              exit 1
           fi
           sleep ${local.node_connection_check_retry_interval_seconds}
        done'
        EOT
  }
}

resource "null_resource" "ipmi_wait_worker_node" {
    depends_on = [
        null_resource.ipmi_install_telnet
    ]

    provisioner "local-exec" {
        command = <<-EOT
        /bin/bash -c '
        echo "[*] Waiting for SSH connection of worker node..."
        cnt=0
        while :
        do
           cnt=`expr $cnt + 1`
           echo -e "\x1dclose\x0d" | telnet ${var.worker_node_internal_ip_address} 22
           MASTER_NODE_CONNECTION_STATUS=`echo $?`
           if [ "$MASTER_NODE_CONNECTION_STATUS" = "0" ]; then
              break
           fi
           if [ "$cnt" = "${local.node_connection_check_retry_counts}" ]; then
              echo "Failed to connect to worker node!"
              exit 1
           fi
           sleep ${local.node_connection_check_retry_interval_seconds}
        done'
        EOT
  }
}

##########################################
# pre-check
##########################################
resource "null_resource" "pre_check_os" {
    depends_on = [
        null_resource.ipmi_wait_master_node,
        null_resource.ipmi_wait_worker_node
    ]

    for_each = local.hosts_ips

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "echo \"[*] Checking OS version...\"",
            "CHECK_OS_ID=`lsb_release -i | grep -i \"ubuntu\" > /dev/null 2>&1 ; echo $?`",
            "CHECK_OS_RELEASE=`lsb_release -r | grep -i \"20.04\" > /dev/null 2>&1 ; echo $?`",
            "if [ $CHECK_OS_ID = \"0\" ] && [ $CHECK_OS_RELEASE != \"0\" ]; then",
            "  CHECK_OS_RELEASE=`lsb_release -r | grep -i \"20.10\" > /dev/null 2>&1 ; echo $?`",
            "fi",
            "if [ $CHECK_OS_ID = \"0\" ] && [ $CHECK_OS_RELEASE != \"0\" ]; then",
            "  CHECK_OS_RELEASE=`lsb_release -r | grep -i \"21.04\" > /dev/null 2>&1 ; echo $?`",
            "fi",
            "if [ $CHECK_OS_ID = \"0\" ] && [ $CHECK_OS_RELEASE != \"0\" ]; then",
            "  CHECK_OS_RELEASE=`lsb_release -r | grep -i \"21.10\" > /dev/null 2>&1 ; echo $?`",
            "fi",
            "if [ $CHECK_OS_ID = \"0\" ] && [ $CHECK_OS_RELEASE != \"0\" ]; then",
            "  CHECK_OS_RELEASE=`lsb_release -r | grep -i \"22.04\" > /dev/null 2>&1 ; echo $?`",
            "fi",
            "if [ $CHECK_OS_ID = \"0\" ] && [ $CHECK_OS_RELEASE != \"0\" ]; then",
            "  CHECK_OS_RELEASE=`lsb_release -r | grep -i \"24.04\" > /dev/null 2>&1 ; echo $?`",
            "fi",
            "if [ $CHECK_OS_ID != \"0\" ] || [ $CHECK_OS_RELEASE != \"0\" ]; then",
            "  echo \"[!] This script only supports Ubuntu (20.04, 20.10, 21.04, 21.10, 22.04, 24.04).\"",
            "  exit 1",
            "fi"
        ]
    }
}

resource "null_resource" "pre_check_ipv6" {
    depends_on = [
        null_resource.pre_check_os
    ]

    for_each = local.hosts_ips

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "if [ ! -d \"/proc/sys/net/ipv6/\" ]; then",
            "  echo \"[!] IPv6 is not enabled! Please enable IPv6 and try again.\"",
            "  exit 1",
            "else",
            "  exit 0",
            "fi"
        ]
    }
}

resource "null_resource" "pre_check_create_temp_folder" {
    depends_on = [
        null_resource.pre_check_ipv6
    ]

    for_each = local.hosts_ips

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "mkdir -p ${local.kubernetes_tmp_dir}/"
        ]
    }
}

resource "null_resource" "pre_check_iface_master_node_internal_ip_prefix" {
    depends_on = [
        null_resource.pre_check_create_temp_folder
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "file" {
        source      = "${path.root}/utils"
        destination = "${local.kubernetes_tmp_dir}/"
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            ". ${local.kubernetes_tmp_dir}/utils/ip_util",
            "echo \"[*] Checking if master node's configured internal IP address prefix length is matched...\"",
            "CIDR_INTERNAL=`get_cidr_from_iface_ip ${var.master_node_internal_interface} ${var.master_node_internal_ip_address}; echo $?`",
            "if [ $CIDR_INTERNAL = \"1\" ]; then",
            "  echo \"[!] Can't find IP address same with master_node_internal_ip_address from Master Node's internal interface.\"",
            "  exit 1",
            "elif [ $CIDR_INTERNAL != ${var.master_node_internal_ip_address_prefix_length} ]; then",
            "  echo \"[!] ${var.master_node_internal_ip_address_prefix_length} is not matched with Master Node's internal interface.\"",
            "  exit 1",
            "fi"
        ]
    }
}

resource "null_resource" "pre_check_iface_worker_node_internal_ip_prefix" {
    depends_on = [
        null_resource.pre_check_create_temp_folder
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.worker_node_internal_ip_address
    }

    provisioner "file" {
        source      = "${path.root}/utils"
        destination = "${local.kubernetes_tmp_dir}/"
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            ". ${local.kubernetes_tmp_dir}/utils/ip_util",
            "echo \"[*] Checking if worker node's configured internal IP address prefix length is matched...\"",
            "CIDR_INTERNAL=`get_cidr_from_iface_ip ${var.worker_node_internal_interface} ${var.worker_node_internal_ip_address}; echo $?`",
            "if [ $CIDR_INTERNAL = \"1\" ]; then",
            "  echo \"[!] Can't find IP address same with worker_node_internal_interface from Worker Node's internal interface.\"",
            "  exit 1",
            "elif [ $CIDR_INTERNAL != ${var.worker_node_internal_ip_address_prefix_length} ]; then",
            "  echo \"[!] ${var.worker_node_internal_ip_address_prefix_length} is not matched with Worker Node's internal interface.\"",
            "  exit 1",
            "fi"
        ]
    }
}

resource "null_resource" "pre_check_iface_master_node_external_gateway" {
    depends_on = [
        null_resource.pre_check_create_temp_folder
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            ". ${local.kubernetes_tmp_dir}/utils/ip_util",
            "echo \"[*] Checking if master_node_external_gateway_ip_address is in range of master node's external network...\"",
            "EXTERNAL_NETWORK_ADDRESS=`get_network_address ${var.master_node_external_ip_address} ${var.master_node_external_ip_address_prefix_length}`",
            "STATUS=`echo $?`",
            "if [ $STATUS = \"1\" ]; then",
            "  echo \"[!] Got wrong prefix length value of master_node_external_ip_address_prefix_length.\"",
            "  exit 1",
            "elif [ $STATUS = \"2\" ]; then",
            "  echo \"[!] Got invalid IP address of master_node_external_ip_address.\"",
            "  exit 1",
            "fi",
            "GATEWAY_EXTERNAL_NETWORK_ADDRESS=`get_network_address ${var.master_node_external_gateway_ip_address} ${var.master_node_external_ip_address_prefix_length}`",
            "STATUS=`echo $?`",
            "if [ $STATUS = \"1\" ]; then",
            "  echo \"[!] Got wrong prefix length value of master_node_external_ip_address_prefix_length.\"",
            "  exit 1",
            "elif [ $STATUS = \"2\" ]; then",
            "  echo \"[!] Got invalid IP address of master_node_external_gateway_ip_address.\"",
            "  exit 1",
            "fi",
            "if [ \"$EXTERNAL_NETWORK_ADDRESS\" != \"$GATEWAY_EXTERNAL_NETWORK_ADDRESS\" ]; then",
            "  echo \"[!] master_node_external_gateway_ip_address is not in range of master node's external network.\"",
            "  exit 1",
            "fi"
        ]
    }
}

resource "null_resource" "pre_check_iface_worker_node_external_gateway" {
    depends_on = [
        null_resource.pre_check_create_temp_folder
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.worker_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            ". ${local.kubernetes_tmp_dir}/utils/ip_util",
            "echo \"[*] Checking if worker_node_external_gateway_ip_address is in range of worker node's external network...\"",
            "EXTERNAL_NETWORK_ADDRESS=`get_network_address ${var.worker_node_external_ip_address} ${var.worker_node_external_ip_address_prefix_length}`",
            "STATUS=`echo $?`",
            "if [ $STATUS = \"1\" ]; then",
            "  echo \"[!] Got wrong prefix length value of worker_node_external_ip_address_prefix_length.\"",
            "  exit 1",
            "elif [ $STATUS = \"2\" ]; then",
            "  echo \"[!] Got invalid IP address of worker_node_external_ip_address.\"",
            "  exit 1",
            "fi",
            "GATEWAY_EXTERNAL_NETWORK_ADDRESS=`get_network_address ${var.worker_node_external_gateway_ip_address} ${var.worker_node_external_ip_address_prefix_length}`",
            "STATUS=`echo $?`",
            "if [ $STATUS = \"1\" ]; then",
            "  echo \"[!] Got wrong prefix length value of worker_node_external_ip_address_prefix_length.\"",
            "  exit 1",
            "elif [ $STATUS = \"2\" ]; then",
            "  echo \"[!] Got invalid IP address of worker_node_external_gateway_ip_address.\"",
            "  exit 1",
            "fi",
            "if [ \"$EXTERNAL_NETWORK_ADDRESS\" != \"$GATEWAY_EXTERNAL_NETWORK_ADDRESS\" ]; then",
            "  echo \"[!] worker_node_external_gateway_ip_address is not in range of worker node's external network.\"",
            "  exit 1",
            "fi"
        ]
    }
}

resource "null_resource" "pre_check_kubernetes_pod_network_cidr" {
    depends_on = [
        null_resource.pre_check_iface_master_node_internal_ip_prefix,
        null_resource.pre_check_iface_worker_node_internal_ip_prefix,
        null_resource.pre_check_iface_master_node_external_gateway,
        null_resource.pre_check_iface_worker_node_external_gateway
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            ". ${local.kubernetes_tmp_dir}/utils/ip_util",
            "MASTER_NODE_INTERNAL_IP_ADDRESS=\"${var.master_node_internal_ip_address}\"",
            "MASTER_NODE_INTERNAL_IP_ADDRESS_PREFIX_LENGTH=\"${var.master_node_internal_ip_address_prefix_length}\"",
            "MASTER_NODE_EXTERNAL_IP_ADDRESS=\"${var.master_node_external_ip_address}\"",
            "MASTER_NODE_EXTERNAL_IP_ADDRESS_PREFIX_LENGTH=\"${var.master_node_external_ip_address_prefix_length}\"",
            "WORKER_NODE_INTERNAL_IP_ADDRESS=\"${var.worker_node_internal_ip_address}\"",
            "WORKER_NODE_INTERNAL_IP_ADDRESS_PREFIX_LENGTH=\"${var.worker_node_internal_ip_address_prefix_length}\"",
            "WORKER_NODE_EXTERNAL_IP_ADDRESS=\"${var.worker_node_external_ip_address}\"",
            "WORKER_NODE_EXTERNAL_IP_ADDRESS_PREFIX_LENGTH=\"${var.worker_node_external_ip_address_prefix_length}\"",
            "KUBERNETES_POD_NETWORK_CIDR=\"${var.kubernetes_pod_network_cidr}\"",
            "echo \"[*] Checking master node's internal interface settings are valid...\"",
            "MASTER_INTERNAL_NETWORK_IP=`get_network_address $MASTER_NODE_INTERNAL_IP_ADDRESS $MASTER_NODE_INTERNAL_IP_ADDRESS_PREFIX_LENGTH`",
            "STATUS=`echo $?`",
            "if [ $STATUS = \"1\" ]; then",
            "  echo \"[!] Got wrong prefix length value of master_node_internal_ip_address_prefix_length.\"",
            "  exit 1",
            "elif [ $STATUS = \"2\" ]; then",
            "  echo \"[!] Got invalid IP address of master_node_internal_ip_address.\"",
            "  exit 1",
            "fi",
            "echo \"[*] Checking master node's external interface settings are valid...\"",
            "MASTER_EXTERNAL_NETWORK_IP=`get_network_address $MASTER_NODE_EXTERNAL_IP_ADDRESS $MASTER_NODE_EXTERNAL_IP_ADDRESS_PREFIX_LENGTH`",
            "STATUS=`echo $?`",
            "if [ $STATUS = \"1\" ]; then",
            "  echo \"[!] Got wrong prefix length value of master_node_external_ip_address_prefix_length.\"",
            "  exit 1",
            "elif [ $STATUS = \"2\" ]; then",
            "  echo \"[!] Got invalid IP address of master_node_external_ip_address.\"",
            "  exit 1",
            "fi",
            "echo \"[*] Checking worker node's internal interface settings are valid...\"",
            "WORKER_INTERNAL_NETWORK_IP=`get_network_address $WORKER_NODE_INTERNAL_IP_ADDRESS $WORKER_NODE_INTERNAL_IP_ADDRESS_PREFIX_LENGTH`",
            "STATUS=`echo $?`",
            "if [ $STATUS = \"1\" ]; then",
            "  echo \"[!] Got wrong prefix length value of worker_node_internal_ip_address_prefix_length.\"",
            "  exit 1",
            "elif [ $STATUS = \"2\" ]; then",
            "  echo \"[!] Got invalid IP address of worker_node_internal_ip_address.\"",
            "  exit 1",
            "fi",
            "echo \"[*] Checking worker node's external interface settings are valid...\"",
            "WORKER_EXTERNAL_NETWORK_IP=`get_network_address $WORKER_NODE_EXTERNAL_IP_ADDRESS $WORKER_NODE_EXTERNAL_IP_ADDRESS_PREFIX_LENGTH`",
            "STATUS=`echo $?`",
            "if [ $STATUS = \"1\" ]; then",
            "  echo \"[!] Got wrong prefix length value of worker_node_external_ip_address_prefix_length.\"",
            "  exit 1",
            "elif [ $STATUS = \"2\" ]; then",
            "  echo \"[!] Got invalid IP address of worker_node_external_ip_address.\"",
            "  exit 1",
            "fi",
            "echo \"[*] Checking pod network CIDR is valid...\"",
            "KUBERNETES_POD_NETWORK_CIDR_SPLITED=(`echo $KUBERNETES_POD_NETWORK_CIDR | tr \"/\" \"\\n\"`)",
            "if [ \"$${#KUBERNETES_POD_NETWORK_CIDR_SPLITED[@]}\" != \"2\" ]; then",
            "  echo \"Wrong pod network CIDR! kubernetes_pod_network_cidr must be like 'XXX.XXX.XXX.XXX/XX'.\"",
            "  exit 1",
            "fi",
            "KUBERNETES_POD_NETWORK_IP=$${KUBERNETES_POD_NETWORK_CIDR_SPLITED[0]}",
            "KUBERNETES_POD_NETWORK_PREFIX_LENGTH=$${KUBERNETES_POD_NETWORK_CIDR_SPLITED[1]}",
            "KUBERNETES_POD_NETWORK_IP=`get_network_address $KUBERNETES_POD_NETWORK_IP $KUBERNETES_POD_NETWORK_PREFIX_LENGTH`",
            "STATUS=`echo $?`",
            "if [ $STATUS = \"1\" ]; then",
            "  echo \"[!] Got wrong prefix length value of kubernetes_pod_network_cidr.\"",
            "  exit 1",
            "elif [ $STATUS = \"2\" ]; then",
            "  echo \"[!] Got invalid IP address of kubernetes_pod_network_cidr.\"",
            "  exit 1",
            "fi",
            "echo \"[*] Checking pod network CIDR is not duplicated with other configured subnets...\"",
            "if [ \"$MASTER_INTERNAL_NETWORK_IP\" = \"$KUBERNETES_POD_NETWORK_IP\" ]; then",
            "  echo \"[!] Pod network is duplicated with master node's internal subnet. Use another subnet for kubernetes_pod_network_cidr.\"",
            "  exit 1",
            "elif [ \"$MASTER_EXTERNAL_NETWORK_IP\" = \"$KUBERNETES_POD_NETWORK_IP\" ]; then",
            "  echo \"[!] Pod network is duplicated with master node's external subnet. Use another subnet for kubernetes_pod_network_cidr.\"",
            "  exit 1",
            "elif [ \"$WORKER_INTERNAL_NETWORK_IP\" = \"$KUBERNETES_POD_NETWORK_IP\" ]; then",
            "  echo \"[!] Pod network is duplicated with worker node's internal subnet. Use another subnet for kubernetes_pod_network_cidr.\"",
            "  exit 1",
            "elif [ \"$WORKER_EXTERNAL_NETWORK_IP\" = \"$KUBERNETES_POD_NETWORK_IP\" ]; then",
            "  echo \"[!] Pod network is duplicated with worker node's external subnet. Use another subnet for kubernetes_pod_network_cidr.\"",
            "  exit 1",
            "fi"
        ]
    }
}

##########################################
# install
##########################################

########### reconfigure_network ##########
data "template_file" "install_reconfigure_network_template_master" {
    depends_on = [
        null_resource.pre_check_kubernetes_pod_network_cidr
    ]

    template = file("${path.root}/netplan/999-netplan_kubernetes.tpl")

    vars = {
        internal_interface = var.master_node_internal_interface
        internal_ip_address = var.master_node_internal_ip_address
        internal_ip_address_prefix_length = var.master_node_internal_ip_address_prefix_length
        external_interface = var.master_node_external_interface
        external_ip_address = var.master_node_external_ip_address
        external_ip_address_prefix_length = var.master_node_external_ip_address_prefix_length
        external_gateway_ip_address = var.master_node_external_gateway_ip_address
    }
}

data "template_file" "install_reconfigure_network_template_worker" {
    depends_on = [
        null_resource.pre_check_kubernetes_pod_network_cidr
    ]

    template = file("${path.root}/netplan/999-netplan_kubernetes.tpl")

    vars = {
        internal_interface = var.worker_node_internal_interface
        internal_ip_address = var.worker_node_internal_ip_address
        internal_ip_address_prefix_length = var.worker_node_internal_ip_address_prefix_length
        external_interface = var.worker_node_external_interface
        external_ip_address = var.worker_node_external_ip_address
        external_ip_address_prefix_length = var.worker_node_external_ip_address_prefix_length
        external_gateway_ip_address = var.worker_node_external_gateway_ip_address
    }
}

data "template_file" "install_reconfigure_network_template_network_manager_master" {
    depends_on = [
        null_resource.pre_check_kubernetes_pod_network_cidr
    ]

    template = file("${path.root}/network-manager/nmcli_configure.tpl")

    vars = {
        external_interface = var.master_node_external_interface
        external_ip_address = var.master_node_external_ip_address
        external_ip_address_prefix_length = var.master_node_external_ip_address_prefix_length
        external_gateway_ip = var.master_node_external_gateway_ip_address
        internal_interface = var.master_node_internal_interface
        internal_ip_address = var.master_node_internal_ip_address
        internal_ip_address_prefix_length = var.master_node_internal_ip_address_prefix_length
    }
}

data "template_file" "install_reconfigure_network_template_network_manager_worker" {
    depends_on = [
        null_resource.pre_check_kubernetes_pod_network_cidr
    ]

    template = file("${path.root}/network-manager/nmcli_configure.tpl")

    vars = {
        external_interface = var.worker_node_external_interface
        external_ip_address = var.worker_node_external_ip_address
        external_ip_address_prefix_length = var.worker_node_external_ip_address_prefix_length
        external_gateway_ip = var.worker_node_external_gateway_ip_address
        internal_interface = var.worker_node_internal_interface
        internal_ip_address = var.worker_node_internal_ip_address
        internal_ip_address_prefix_length = var.worker_node_internal_ip_address_prefix_length
    }
}

resource "null_resource" "install_reconfigure_network_master" {
    depends_on = [
        data.template_file.install_reconfigure_network_template_master,
        data.template_file.install_reconfigure_network_template_network_manager_master
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "file" {
        content     = data.template_file.install_reconfigure_network_template_master.rendered
        destination = "${local.kubernetes_tmp_dir}/999-netplan_kubernetes.yaml"
    }

    provisioner "file" {
        content     = data.template_file.install_reconfigure_network_template_network_manager_master.rendered
        destination = "${local.kubernetes_tmp_dir}/nmcli_configure"
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "echo \"[*] Checking if Network Manager is installed...\"",
            "NETWORK_MANAGER_INSTALLED=`dpkg -S network-manager | grep '/usr/share/doc/network-manager/' > /dev/null 2>&1 ; echo $?`",
            "if [ $NETWORK_MANAGER_INSTALLED = \"0\" ]; then",
            "  echo \"[*] Running Network Manager script...\"",
            "  chmod 755 ${local.kubernetes_tmp_dir}/nmcli_configure",
            "  ${local.kubernetes_tmp_dir}/nmcli_configure",
            "else",
            "  echo \"[*] Running netplan...\"",
            "  cp -f ${local.kubernetes_tmp_dir}/999-netplan_kubernetes.yaml /etc/netplan/999-netplan_kubernetes.yaml",
            "  netplan apply",
            "fi"
        ]
    }

    provisioner "local-exec" {
        command = <<-EOT
        /bin/bash -c '
        sleep ${local.network_reconfigure_wait_time_seconds}
        '
        EOT
    }
}

resource "null_resource" "install_reconfigure_network_worker" {
    depends_on = [
        data.template_file.install_reconfigure_network_template_worker,
        data.template_file.install_reconfigure_network_template_network_manager_worker
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.worker_node_internal_ip_address
    }

    provisioner "file" {
        content     = data.template_file.install_reconfigure_network_template_worker.rendered
        destination = "${local.kubernetes_tmp_dir}/999-netplan_kubernetes.yaml"
    }

    provisioner "file" {
        content     = data.template_file.install_reconfigure_network_template_network_manager_worker.rendered
        destination = "${local.kubernetes_tmp_dir}/nmcli_configure"
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "echo \"[*] Checking if Network Manager is installed...\"",
            "NETWORK_MANAGER_INSTALLED=`dpkg -S network-manager | grep '/usr/share/doc/network-manager/' > /dev/null 2>&1 ; echo $?`",
            "if [ $NETWORK_MANAGER_INSTALLED = \"0\" ]; then",
            "  echo \"[*] Running Network Manager script...\"",
            "  chmod 755 ${local.kubernetes_tmp_dir}/nmcli_configure",
            "  ${local.kubernetes_tmp_dir}/nmcli_configure",
            "else",
            "  echo \"[*] Running netplan...\"",
            "  cp -f ${local.kubernetes_tmp_dir}/999-netplan_kubernetes.yaml /etc/netplan/999-netplan_kubernetes.yaml",
            "  netplan apply",
            "fi"
        ]
    }

    provisioner "local-exec" {
        command = <<-EOT
        /bin/bash -c '
        sleep ${local.network_reconfigure_wait_time_seconds}
        '
        EOT
    }
}

############ Software Updates ############
resource "null_resource" "software_updates_stop_unattended_upgrades" {
    depends_on = [
        null_resource.install_reconfigure_network_master,
        null_resource.install_reconfigure_network_worker
    ]

    for_each = local.hosts_ips

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "systemctl stop unattended-upgrades"
        ]
    }
}

resource "null_resource" "software_updates_apt_upgrade" {
    depends_on = [
        null_resource.software_updates_stop_unattended_upgrades
    ]

    for_each = local.hosts_ips

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "apt update",
            "apt upgrade -y",
            "apt dist-upgrade -y"
        ]
    }
}

############### hosts_init ###############
resource "null_resource" "install_hosts_init_setup_hostname_master" {
    depends_on = [
        null_resource.software_updates_apt_upgrade
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "echo \"[*] Setting master node's hostname...\"",
            "hostnamectl set-hostname ${var.master_node_hostname}",
            "STATUS=`echo $?`",
            "if [ $STATUS != 0 ]; then",
            "  echo \"[!] Failed to set master node's hostname.\"",
            "  exit 1",
            "fi",
            "sed -i '/'\"127.0.1.1\"'/d' /etc/hosts",
            "echo \"127.0.1.1 ${var.master_node_hostname}\" >> /etc/hosts"
        ]
    }
}

resource "null_resource" "install_hosts_init_setup_hosts_file_master" {
    depends_on = [
        null_resource.install_hosts_init_setup_hostname_master
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "echo \"[*] Writing hosts file...\"",
            "sed -i '/'\"${var.worker_node_internal_ip_address}\"' '\"${var.worker_node_hostname}\"'/d' /etc/hosts",
            "echo \"${var.worker_node_internal_ip_address} ${var.worker_node_hostname}\" >> /etc/hosts",
            "STATUS=`echo $?`",
            "if [ $STATUS != 0 ]; then",
            "  echo \"[!] Failed to write hosts file.\"",
            "  exit 1",
            "fi"
        ]
    }
}

resource "null_resource" "install_hosts_install_sshpass" {
    depends_on = [
        null_resource.install_hosts_init_setup_hosts_file_master
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "apt update && apt install -y sshpass"
        ]
    }
}

resource "null_resource" "install_hosts_init_register_ssh_key" {
    depends_on = [
        null_resource.install_hosts_install_sshpass
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "echo \"[*] Getting SSH public key from worker node...\"",
            "echo \"y\" | ssh-keygen -t rsa -q -f \"$HOME/.ssh/id_rsa\" -N \"\"",
            "sed -i '/'\"${var.worker_node_hostname}\"'/d' ~/.ssh/known_hosts > /dev/null 2>&1",
            "sed -i '/'\"${var.worker_node_internal_ip_address}\"'/d' ~/.ssh/known_hosts > /dev/null 2>&1",
            "ssh-keyscan -t rsa ${var.worker_node_hostname} >> ~/.ssh/known_hosts",
            "ssh-keyscan -t rsa ${var.worker_node_internal_ip_address} >> ~/.ssh/known_hosts",
            "STATUS=`echo $?`",
            "if [ $STATUS != 0 ]; then",
            "  echo \"[!] Failed to get SSH public key from worker node.\"",
            "  exit 1",
            "fi",
            "echo \"[*] Registering master node's SSH key to worker node...\"",
            "sshpass -p \"${var.kubernetes_nodes_ssh_root_password}\" ssh-copy-id root@${var.worker_node_hostname}",
            "STATUS=`echo $?`",
            "if [ $STATUS != 0 ]; then",
            "  echo \"[!] Failed to register master node's SSH key to worker node.\"",
            "  exit 1",
            "fi"
        ]
    }
}

resource "null_resource" "install_hosts_init_setup_hostname_worker" {
    depends_on = [
        null_resource.install_hosts_init_register_ssh_key
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.worker_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "echo \"[*] Setting worker node's hostname...\"",
            "hostnamectl set-hostname ${var.worker_node_hostname}",
            "STATUS=`echo $?`",
            "if [ $STATUS != 0 ]; then",
            "  echo \"[!] Failed to set worker node's hostname.\"",
            "  exit 1",
            "fi",
            "sed -i '/'\"127.0.1.1\"'/d' /etc/hosts",
            "echo \"127.0.1.1 ${var.worker_node_hostname}\" >> /etc/hosts"
        ]
    }
}

resource "null_resource" "install_hosts_init_setup_hosts_file_worker" {
    depends_on = [
        null_resource.install_hosts_init_setup_hostname_worker
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.worker_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "echo \"[*] Modifyting worker node's hosts file...\"",
            "sed -i '/'\"${var.master_node_internal_ip_address}\"' '\"${var.master_node_hostname}\"'/d' /etc/hosts",
            "echo \"${var.master_node_internal_ip_address} ${var.master_node_hostname}\" >> /etc/hosts",
            "STATUS=`echo $?`",
            "if [ $STATUS != 0 ]; then",
            "  echo \"[!] Failed to modify worker node's hosts file.\"",
            "  exit 1",
            "fi"
        ]
    }
}

################## cri-o #################
resource "null_resource" "cri_o_configure_kernel" {
    depends_on = [
        null_resource.install_hosts_init_setup_hosts_file_worker
    ]

    for_each = local.hosts_ips

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "cat <<EOF | sudo tee /etc/modules-load.d/crio.conf",
            "overlay",
            "br_netfilter",
            "EOF",
            "modprobe overlay",
            "modprobe br_netfilter",
            "cat <<EOF | sudo tee /etc/sysctl.d/99-crio.conf",
            "net.bridge.bridge-nf-call-iptables  = 1",
            "net.bridge.bridge-nf-call-ip6tables = 1",
            "net.ipv4.ip_forward                 = 1",
            "EOF",
            "sysctl -p /etc/sysctl.d/99-crio.conf"
        ]
    }
}

resource "null_resource" "cri_o_install" {
    depends_on = [
        null_resource.cri_o_configure_kernel
    ]

    for_each = local.hosts_ips

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "echo \"deb [signed-by=/etc/apt/keyrings/cri-o-apt-keyring.gpg] https://download.opensuse.org/repositories/isv:/cri-o:/stable:/v${var.kubernetes_version}/deb/ /\" | tee /etc/apt/sources.list.d/cri-o.list",
            "rm -f /etc/apt/keyrings/cri-o-apt-keyring.gpg",
            "mkdir -p /etc/apt/keyrings",
            "curl -fsSL https://download.opensuse.org/repositories/isv:/cri-o:/stable:/v${var.kubernetes_version}/deb/Release.key | gpg --dearmor -o /etc/apt/keyrings/cri-o-apt-keyring.gpg",
            "apt-get update",
            "apt-get install -y cri-o cri-tools"
        ]
    }
}

resource "null_resource" "cri_o_start" {
    depends_on = [
        null_resource.cri_o_install
    ]

    for_each = local.hosts_ips

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "systemctl daemon-reload",
            "systemctl enable crio --now"
        ]
    }
}

################ kubeadm #################
resource "null_resource" "kubeadm_install_curl" {
    depends_on = [
        null_resource.cri_o_install
    ]

    for_each = local.hosts_ips

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "apt-get update",
            "apt-get install -y apt-transport-https ca-certificates curl"
        ]
    }
}

resource "null_resource" "kubeadm_add_kubernetes_repository" {
    depends_on = [
        null_resource.kubeadm_install_curl
    ]

    for_each = local.hosts_ips

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "rm -f /etc/apt/keyrings/kubernetes-apt-keyring.gpg",
            "curl -fsSL https://pkgs.k8s.io/core:/stable:/v${var.kubernetes_version}/deb/Release.key | sudo gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg",
            "echo \"deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v${var.kubernetes_version}/deb/ /\" | sudo tee /etc/apt/sources.list.d/kubernetes.list"
        ]
    }
}

resource "null_resource" "kubeadm_install_kubeadm" {
    depends_on = [
        null_resource.kubeadm_add_kubernetes_repository
    ]

    for_each = local.hosts_ips

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "apt update",
            "apt install -y kubelet>=${var.kubernetes_version} kubeadm>=${var.kubernetes_version} kubectl>=${var.kubernetes_version}",
            "apt-mark hold kubelet kubeadm kubectl"
        ]
    }
}

resource "null_resource" "kubeadm_turn_off_swap" {
    depends_on = [
        null_resource.kubeadm_install_kubeadm
    ]

    for_each = local.hosts_ips

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = each.key
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "swapoff -a",
            "sed -i '/swap/s/^/#/' /etc/fstab"
        ]
    }
}

resource "null_resource" "kubeadm_create_cluster" {
    depends_on = [
        null_resource.kubeadm_turn_off_swap
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "kubeadm init --apiserver-advertise-address=${var.master_node_external_ip_address} --pod-network-cidr=${var.kubernetes_pod_network_cidr}"
        ]
    }
}

resource "null_resource" "kubeadm_join_cluster" {
    depends_on = [
        null_resource.kubeadm_create_cluster
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "CLUSTER_JOIN_COMMAND=`kubeadm token create --print-join-command`",
            "STATUS=`echo $?`",
            "if [ $STATUS != 0 ]; then",
            "  echo \"[!] Failed to get the cluster join command.\"",
            "  exit 1",
            "fi",
            "sshpass -p \"${var.kubernetes_nodes_ssh_root_password}\" ssh root@${var.worker_node_internal_ip_address} $CLUSTER_JOIN_COMMAND",
            "STATUS=`echo $?`",
            "if [ $STATUS != 0 ]; then",
            "  echo \"[!] Failed to join the cluster.\"",
            "  exit 1",
            "fi"
        ]
    }
}

resource "null_resource" "kubectl_register_kube_config" {
    depends_on = [
        null_resource.kubeadm_join_cluster
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "echo \"[*] Registering Kube Config...\"",
            "sed -i '/KUBECONFIG/d' /root/.bashrc",
            "echo \"export KUBECONFIG=/etc/kubernetes/admin.conf\" >> /root/.bashrc"
        ]
    }
}

resource "null_resource" "kubectl_register_kubectl_alias" {
    depends_on = [
        null_resource.kubectl_register_kube_config
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "echo \"[*] Registering kubectl alias...\"",
            "kubectl completion bash > /etc/bash_completion.d/kubectl",
            "echo 'alias k=kubectl' >> /root/.bashrc",
            "echo 'complete -F __start_kubectl k' >> /root/.bashrc"
        ]
    }
}

resource "null_resource" "helm_install" {
    depends_on = [
        null_resource.kubectl_register_kubectl_alias
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "sudo apt-get install -y curl gpg apt-transport-https",
            "curl -fsSL https://packages.buildkite.com/helm-linux/helm-debian/gpgkey | gpg --dearmor | sudo tee /usr/share/keyrings/helm.gpg > /dev/null",
            "echo \"deb [signed-by=/usr/share/keyrings/helm.gpg] https://packages.buildkite.com/helm-linux/helm-debian/any/ any main\" | sudo tee /etc/apt/sources.list.d/helm-stable-debian.list",
            "sudo apt-get update",
            "sudo apt-get install -y helm"
        ]
    }
}

resource "null_resource" "kubernetes_install_calico" {
    depends_on = [
        null_resource.helm_install
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "export KUBECONFIG=/etc/kubernetes/admin.conf",
            "helm uninstall -n tigera-operator calico > /dev/null 2>&1",
            "kubectl patch -n calico-system ServiceAccount/calico-node --type json --patch='[{\"op\":\"remove\",\"path\":\"/metadata/finalizers\"}]' > /dev/null 2>&1",
            "kubectl delete ns calico-system --grace-period=0 --force > /dev/null 2>&1",
            "kubectl delete ns calico-apiserver --grace-period=0 --force > /dev/null 2>&1",
            "kubectl delete ns tigera-operator --grace-period=0 --force > /dev/null 2>&1",
            "helm repo add projectcalico https://projectcalico.docs.tigera.io/charts",
            "helm repo update projectcalico",
            "helm template calico-crds projectcalico/crd.projectcalico.org.v1 --version v${var.calico_version} | kubectl apply --server-side -f -",
            "kubectl create namespace tigera-operator",
            "helm install calico projectcalico/tigera-operator --version v${var.calico_version} --namespace tigera-operator"
        ]
    }
}

resource "null_resource" "kubernetes_wait_calico_running" {
    depends_on = [
        null_resource.kubernetes_install_calico
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "export KUBECONFIG=/etc/kubernetes/admin.conf",
            "echo \"[*] Waiting for all Calico pods to run...\"",
            "cnt=0",
            "while :",
            "do",
            "  cnt=`expr $cnt + 1`",
            "  CALICO_SYSTEM_OK=\"0\"",
            "  CALICO_SYSTEM_RUNNING=`kubectl get po -n calico-system --field-selector status.phase=Running 2>&1 | tail -n+2 | wc -l`",
            "  CALICO_SYSTEM_NOT_RUNNING=`kubectl get po -n calico-system --field-selector status.phase!=Running 2>&1 | tail -n+2 | wc -l`",
            "  if [ \"$CALICO_SYSTEM_RUNNING\" -gt \"0\" ] && [ \"$CALICO_SYSTEM_NOT_RUNNING\" = \"0\" ]; then",
            "    CALICO_SYSTEM_OK=\"1\"",
            "  fi",
            "  CALICO_API_SERVER_OK=\"0\"",
            "  CALICO_API_SERVER_RUNNING=`kubectl get po -n calico-apiserver --field-selector status.phase=Running 2>&1 | tail -n+2 | wc -l`",
            "  CALICO_API_SERVER_NOT_RUNNING=`kubectl get po -n calico-apiserver --field-selector status.phase!=Running 2>&1 | tail -n+2 | wc -l`",
            "  if [ \"$CALICO_SYSTEM_RUNNING\" -gt \"0\" ] && [ \"$CALICO_SYSTEM_NOT_RUNNING\" = \"0\" ]; then",
            "    CALICO_API_SERVER_OK=\"1\"",
            "  fi",
            "  if [ \"$CALICO_SYSTEM_OK\" = \"1\" ] && [ \"$CALICO_API_SERVER_OK\" = \"1\" ]; then",
            "    break",
            "  fi",
            "  if [ \"$cnt\" = \"${local.pods_running_check_retry_counts}\" ]; then",
            "    echo \"[!] It seems Calico is not running correctly! Please check your cluster.\"",
            "    exit 1",
            "  fi",
            "  sleep ${local.pods_running_check_retry_interval_seconds}",
            "done"
        ]
    }
}

data "template_file" "metallb_ip_address_pool" {
    depends_on = [
        null_resource.kubernetes_wait_calico_running
    ]

    template = file("${path.root}/metallb/IPAddressPool.yaml.tpl")

    vars = {
        ip_pool_start_ip_address = var.metallb_ip_pool_start_ip_address
        ip_pool_end_ip_address = var.metallb_ip_pool_end_ip_address
    }
}

resource "null_resource" "kubernetes_install_metallb" {
    depends_on = [
        data.template_file.metallb_ip_address_pool
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "export KUBECONFIG=/etc/kubernetes/admin.conf",
            "kubectl delete ns metallb-system --grace-period=0 --force > /dev/null 2>&1",
            "kubectl apply -f https://raw.githubusercontent.com/metallb/metallb/v${var.metallb_version}/config/manifests/metallb-native.yaml",
            "echo \"[*] Waiting for all MetalLB pods to run...\"",
            "cnt=0",
            "while :",
            "do",
            "  cnt=`expr $cnt + 1`",
            "  METALLB_SYSTEM_RUNNING=`kubectl get po -n metallb-system --field-selector status.phase=Running 2>&1 | tail -n+2 | wc -l`",
            "  METALLB_SYSTEM_NOT_RUNNING=`kubectl get po -n metallb-system --field-selector status.phase!=Running 2>&1 | tail -n+2 | wc -l`",
            "  if [ \"$METALLB_SYSTEM_RUNNING\" -gt \"0\" ] && [ \"$METALLB_SYSTEM_NOT_RUNNING\" = \"0\" ]; then",
            "    break",
            "  fi",
            "  if [ \"$cnt\" = \"${local.pods_running_check_retry_counts}\" ]; then",
            "    echo \"[!] It seems MetalLB is not running correctly! Please check your cluster.\"",
            "    exit 1",
            "  fi",
            "  sleep ${local.pods_running_check_retry_interval_seconds}",
            "done"
        ]
    }
}

resource "null_resource" "kubernetes_delete_metallb_webhook_service" {
    depends_on = [
        null_resource.kubernetes_install_metallb
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "export KUBECONFIG=/etc/kubernetes/admin.conf",
            "echo \"[*] Deleting MetalLB's webhook-service...\"",
            "kubectl delete validatingwebhookconfigurations metallb-webhook-configuration",
            "STATUS=`echo $?`",
            "if [ $STATUS != 0 ]; then",
            "   echo \"Failed to delete MetalLB's webhook-service!\"",
            "   exit 1",
            "fi"
        ]
    }
}

resource "null_resource" "kubernetes_add_metallb_ip_address_pool" {
    depends_on = [
        null_resource.kubernetes_delete_metallb_webhook_service
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "file" {
        content     = data.template_file.metallb_ip_address_pool.rendered
        destination = "/root/IPAddressPool.yaml"
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "export KUBECONFIG=/etc/kubernetes/admin.conf",
            "kubectl apply -f /root/IPAddressPool.yaml",
            "STATUS=`echo $?`",
            "if [ $STATUS != 0 ]; then",
            "  echo \"[!] Failed create IP address pool for MetalLB.\"",
            "  exit 1",
            "fi"
        ]
    }
}

resource "null_resource" "calicoctl_install" {
    depends_on = [
        null_resource.kubernetes_wait_calico_running
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "curl -L https://github.com/projectcalico/calico/releases/download/v${var.calico_version}/calicoctl-linux-amd64 -o /usr/local/bin/calicoctl",
            "chmod 755 /usr/local/bin/calicoctl"
        ]
    }
}

resource "null_resource" "kubernetes_remove_master_node_taint" {
    depends_on = [
        null_resource.kubernetes_add_metallb_ip_address_pool
    ]

    connection {
        type     = "ssh"
        user     = "root"
        password = var.kubernetes_nodes_ssh_root_password
        host     = var.master_node_internal_ip_address
    }

    provisioner "remote-exec" {
        inline = [
            "#!/bin/bash",
            "export KUBECONFIG=/etc/kubernetes/admin.conf",
            "kubectl taint nodes ${var.master_node_hostname} node-role.kubernetes.io/master-",
            "STATUS=`echo $?`",
            "if [ $STATUS != 0 ]; then",
            "  kubectl taint nodes ${var.master_node_hostname} node-role.kubernetes.io/control-plane-",
            "fi"
        ]
    }
}
