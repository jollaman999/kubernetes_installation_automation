## Quick Guide

1. 필요 노드: 2대 (Master/Worker 겸용 노드, Worker 전용 노드)
   
2. terraform.tfvars 에 Kubernetes 버전 및 환경에 따라 kubernetes_version, calico_version, metallb_version, metallb_ip_pool_* 를 설정한다.

3. terraform.tfvars 의 `master_node_*`, `worker_node_*` 설정들을 각 Node의 환경에 맞게 설정한다.

4. 현재 이 레포지토리의 kubernetes 폴더 전체를 Master 노드에 복사한다.

5. Master 노드에 접속하여 복사한 kubernetes 폴더로 이동한다.

6. `sudo ./clean_terraform_states.sh` 를 실행 한다.

7. `sudo ./install_kubernetes` 를 실행 한다.

8. 설치중 에러가 날 경우 에러를 해결하고 난 후 `sudo ./install_kubernetes` 를 다시 실행 한다.
