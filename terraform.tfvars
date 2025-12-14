/* Infra Configuration Settings */
enable_infra_configuration = false

/* Kubernetes Settings */
kubernetes_version = "1.34"
kubernetes_pod_network_cidr = "172.16.0.0/24"

/* Node Settings */
kubernetes_nodes_ssh_root_password = "****"
// master
master_node_hostname = "k8s-master.example.com"
master_node_internal_ip_address = "172.31.10.10"
master_node_internal_ip_address_prefix_length = "24"
master_node_internal_interface = "eth0"
master_node_external_ip_address = "192.168.10.10"
master_node_external_ip_address_prefix_length = "24"
master_node_external_gateway_ip_address = "192.168.10.1"
master_node_external_interface = "eth1"
// worker
worker_node_hostname = "k8s-worker.example.com"
worker_node_internal_ip_address = "172.31.10.11"
worker_node_internal_ip_address_prefix_length = "24"
worker_node_internal_interface = "eth0"
worker_node_external_ip_address = "192.168.10.11"
worker_node_external_ip_address_prefix_length = "24"
worker_node_external_gateway_ip_address = "192.168.10.1"
worker_node_external_interface = "eth1"

/* Calico Settings */
calico_version = "3.31.2"

/* MetalLB Settings */
metallb_version = "0.15.3"
metallb_ip_pool_start_ip_address = "192.168.10.20"
metallb_ip_pool_end_ip_address = "192.168.10.39"
