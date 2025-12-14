/* Infra Configuration Settings */
variable "enable_infra_configuration" {
  description = "인프라 구성 활성화"
  type = bool
  default = false
}
// iSCSI
variable "iscsi_server_ip_address" {
  description = "iSCSI 서버 IP 주소"
  default = ""
}
variable "iscsi_server_ssh_root_password" {
  description = "iSCSI 서버 SSH 접속시 사용할 root 계정 비빌번호"
  type = string
  sensitive = true
  default = ""
}
variable "iscsi_os_volume_target_name_master_node" {
  description = "Master 노드의 iSCSI OS 볼륨 타겟 이름"
  default = "iqn.kubernetes-master_terraform.target"
}
variable "iscsi_os_volume_target_name_worker_node" {
  description = "Compute 노드의 iSCSI OS 볼륨 타겟 이름"
  default = "iqn.kubernetes-worker_terraform.target"
}
variable "iscsi_os_volume_snapshot_name_master_node" {
  description = "Master 노드의 iSCSI OS 볼륨 스냅샷 이름"
  default = ""
}
variable "iscsi_os_volume_snapshot_name_worker_node" {
  description = "Compute 노드의 iSCSI OS 볼륨 스냅샷 이름"
  default = ""
}
variable "iscsi_os_volume_clone_name_master_node" {
  description = "Master 노드의 iSCSI OS 볼륨 클론 이름"
  default = ""
}
variable "iscsi_os_volume_clone_name_worker_node" {
  description = "Compute 노드의 iSCSI OS 볼륨 클론 이름"
  default = ""
}
variable "iscsi_os_volume_size_master_node" {
  description = "Master 노드의 iSCSI OS 볼륨 사이즈"
  default = ""
}
variable "iscsi_os_volume_size_worker_node" {
  description = "Compute 노드의 iSCSI OS 볼륨 사이즈"
  default = ""
}
variable "iscsi_os_volume_root_uuid_master_node" {
  description = "Master 노드의 iSCSI OS 볼륨 root 파티션 UUID"
  default = ""
}
variable "iscsi_os_volume_root_uuid_worker_node" {
  description = "Compute 노드의 iSCSI OS 볼륨 root 파티션 UUID"
  default = ""
}
// DHCP
variable "dhcp_server_ip_address" {
  description = "DHCP 서버 IP 주소"
  default = ""
}
variable "dhcp_server_ssh_root_password" {
  description = "DHCP 서버 SSH 접속시 사용할 root 계정 비빌번호"
  type = string
  sensitive = true
  default = ""
}
variable "dhcp_tftp_server_ip_address" {
  description = "DHCP 서버 설정파일에 작성될 TFTP 서버 주소"
  default = ""
}
variable "dhcp_tftp_server_ssh_root_password" {
  description = "TFTP 서버 접속시 사용할 root 계정 비빌번호"
  type = string
  sensitive = true
  default = ""
}
variable "dhcp_tftp_server_exported_folder_location" {
  description = "TFTP 서버에서 공유된 폴더 경로"
  default = ""
}
variable "dhcp_pxe_target_folder_name" {
  description = "PXE 타겟 폴더명"
  default = "kubernetes_auto_install_terraform"
}
variable "dhcp_nodes_internal_gateway_ip_address" {
  description = "DHCP 서버 설정파일에 작성될 내부 게이트웨이 IP 주소"
  default = ""
}
variable "dhcp_mac_address_master_node" {
  description = "DHCP 서버 설정파일에 작성될 Master 노드의 MAC 주소"
  default = ""
}
variable "dhcp_mac_address_worker_node" {
  description = "DHCP 서버 설정파일에 작성될 Compute 노드의 MAC 주소"
  default = ""
}
variable "ipmi_ip_address_master_node" {
  description = "Master 노드 IPMI IP 주소"
  default = ""
}
variable "ipmi_user_name_master_node" {
  description = "Master 노드 IPMI 사용자 이름"
  default = ""
}
variable "ipmi_user_password_master_node" {
  description = "Master 노드 IPMI 사용자 암호"
  type = string
  sensitive = true
  default = ""
}
variable "ipmi_ip_address_worker_node" {
  description = "Compute 노드 IPMI IP 주소"
  default = ""
}
variable "ipmi_user_name_worker_node" {
  description = "Compute 노드 IPMI 사용자 이름"
  default = ""
}
variable "ipmi_user_password_worker_node" {
  description = "Compute 노드 IPMI 사용자 암호"
  type = string
  sensitive = true
  default = ""
}

/* Kubernetes Settings */
variable "kubernetes_version" {
  description = "Kubernetes 버전"
  type = string
  default = "1.26"
}
variable "kubernetes_pod_network_cidr" {
  description = "Kubernetes Pod 네트워크 주소 (CIDR 형태)"
}

/* Node Settings */
variable "kubernetes_nodes_ssh_root_password" {
  description = "노드 SSH 접속시 사용할 root 계정 비빌번호"
  type = string
  sensitive = true
}
// master
variable "master_node_hostname" {
  description = "Master 노드 호스트명"
  default = "master"
}
variable "master_node_internal_ip_address" {
  description = "Master 노드 내부 인터페이스 IP 주소"
}
variable "master_node_internal_ip_address_prefix_length" {
  description = "Master 노드 내부 인터페이스 IP 주소 서브넷 마스크 Prefix"
}
variable "master_node_internal_interface" {
  description = "Master 노드 내부 인터페이스명"
}
variable "master_node_external_ip_address" {
  description = "Master 노드 외부 인터페이스 IP 주소"
}
variable "master_node_external_ip_address_prefix_length" {
  description = "Master 노드 외부 인터페이스 IP 주소 서브넷 마스크 Prefix"
}
variable "master_node_external_gateway_ip_address" {
  description = "Master 노드 외부 인터페이스 게이트웨이 IP"
}
variable "master_node_external_interface" {
  description = "Master 노드 외부 인터페이스명"
}
// worker
variable "worker_node_hostname" {
  description = "Compute 노드 호스트명"
  default = "worker-node"
}
variable "worker_node_internal_ip_address" {
  description = "Compute 노드 내부 인터페이스 IP 주소"
}
variable "worker_node_internal_ip_address_prefix_length" {
  description = "Compute 노드 내부 인터페이스 IP 주소 서브넷 마스크 Prefix"
}
variable "worker_node_external_gateway_ip_address" {
  description = "Master 노드 외부 인터페이스 게이트웨이 IP"
}
variable "worker_node_internal_interface" {
  description = "Compute 노드 내부 인터페이스명"
}
variable "worker_node_external_ip_address" {
  description = "Compute 노드 외부 인터페이스 IP 주소"
}
variable "worker_node_external_ip_address_prefix_length" {
  description = "Compute 노드 외부 인터페이스 IP 주소 서브넷 마스크 Prefix"
}
variable "worker_node_external_interface" {
  description = "Compute 노드 외부 인터페이스명"
}

/* Calico Settings */
variable "calico_version" {
  description = "Calico 버전"
}

/* MetalLB Settings */
variable "metallb_version" {
  description = "MetalLB 버전"
}
variable "metallb_ip_pool_start_ip_address" {
  description = "MetalLB IP 풀 시작 IP 주소"
}
variable "metallb_ip_pool_end_ip_address" {
  description = "MetalLB IP 풀 마지막 IP 주소"
}
