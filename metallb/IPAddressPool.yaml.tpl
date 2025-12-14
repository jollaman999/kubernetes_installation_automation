apiVersion: metallb.io/v1beta1
kind: IPAddressPool
metadata:
  name: ext-pool
  namespace: metallb-system
spec:
  addresses:
  - ${ip_pool_start_ip_address}-${ip_pool_end_ip_address}
---
apiVersion: metallb.io/v1beta1
kind: L2Advertisement
metadata:
  name: l2-adv
  namespace: metallb-system
spec:
  ipAddressPools:
  - ext-pool
