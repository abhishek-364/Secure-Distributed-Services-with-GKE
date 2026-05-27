gcloud services enable --project=qwiklabs-gcp-00-373df7846157 container.googleapis.com mesh.googleapis.com gkehub.googleapis.com
gcloud compute addresses create us-west1-nat-ip   --project=qwiklabs-gcp-00-373df7846157   --region=us-west1
export NAT_REGION_1_IP_ADDR=$(gcloud compute addresses describe us-west1-nat-ip \
  --project=qwiklabs-gcp-00-373df7846157 \
  --region=us-west1 \
  --format='value(address)')
export NAT_REGION_1_IP_NAME=$(gcloud compute addresses describe us-west1-nat-ip \
  --project=qwiklabs-gcp-00-373df7846157 \
  --region=us-west1 \
  --format='value(name)')
gcloud compute routers create rtr-us-west1   --network=default   --region us-west1
gcloud compute routers nats create nat-gw-us-west1   --router=rtr-us-west1   --region us-west1   --nat-external-ip-pool=${NAT_REGION_1_IP_NAME}   --nat-all-subnet-ip-ranges   --enable-logging
gcloud compute firewall-rules create all-pods-and-master-ipv4-cidrs   --project qwiklabs-gcp-00-373df7846157   --network default   --allow all   --direction INGRESS   --source-ranges 172.16.0.0/28,172.16.1.0/28,172.16.2.0/28,0.0.0.0/0
export CLOUDSHELL_IP=$(dig +short myip.opendns.com @resolver1.opendns.com)
export LAB_VM_IP=$(gcloud compute instances describe lab-setup --format='get(networkInterfaces[0].accessConfigs[0].natIP)' --zone=us-west1-a)
gcloud container clusters create cluster1   --project qwiklabs-gcp-00-373df7846157   --zone=us-west1-a   --machine-type "e2-standard-4"   --num-nodes "2" --min-nodes "2" --max-nodes "2"   --enable-ip-alias --enable-autoscaling   --workload-pool=qwiklabs-gcp-00-373df7846157.svc.id.goog   --enable-private-nodes   --master-ipv4-cidr=172.16.0.0/28   --enable-master-authorized-networks   --master-authorized-networks $NAT_REGION_1_IP_ADDR/32,$CLOUDSHELL_IP/32,$LAB_VM_IP/32 --async
gcloud container clusters create cluster2   --project qwiklabs-gcp-00-373df7846157   --zone=us-west1-a   --machine-type "e2-standard-4"   --num-nodes "2" --min-nodes "2" --max-nodes "2"   --enable-ip-alias --enable-autoscaling   --workload-pool=qwiklabs-gcp-00-373df7846157.svc.id.goog   --enable-private-nodes   --master-ipv4-cidr=172.16.1.0/28   --enable-master-authorized-networks   --master-authorized-networks $NAT_REGION_1_IP_ADDR/32,$CLOUDSHELL_IP/32,$LAB_VM_IP/32
gcloud container clusters list
touch ~/asm-kubeconfig && export KUBECONFIG=~/asm-kubeconfig
gcloud container clusters get-credentials cluster1 --zone us-west1-a
gcloud container clusters get-credentials cluster2 --zone us-west1-a
kubectl config rename-context gke_qwiklabs-gcp-00-373df7846157_us-west1-a_cluster1 cluster1
kubectl config rename-context gke_qwiklabs-gcp-00-373df7846157_us-west1-a_cluster2 cluster2
kubectl config get-contexts --output="name"
gcloud container fleet memberships register cluster1 --gke-cluster=us-west1-a/cluster1 --enable-workload-identity
gcloud container fleet memberships register cluster2 --gke-cluster=us-west1-a/cluster2 --enable-workload-identity
export CLOUDSHELL_IP=$(dig +short myip.opendns.com @resolver1.opendns.com)
export LAB_VM_IP=$(gcloud compute instances describe lab-setup --format='get(networkInterfaces[0].accessConfigs[0].natIP)' --zone=us-west1-a)
export NAT_REGION_1_IP_ADDR=$(gcloud compute addresses describe us-west1-nat-ip \
  --project=qwiklabs-gcp-00-373df7846157 \
  --region=us-west1 \
  --format='value(address)')
gcloud container clusters update cluster1   --zone=us-west1-a   --enable-master-authorized-networks   --master-authorized-networks $NAT_REGION_1_IP_ADDR/32,$CLOUDSHELL_IP/32,$LAB_VM_IP/32
gcloud container clusters update cluster2   --zone=us-west1-a   --enable-master-authorized-networks   --master-authorized-networks $NAT_REGION_1_IP_ADDR/32,$CLOUDSHELL_IP/32,$LAB_VM_IP/32
gcloud container fleet mesh update --management automatic --memberships cluster1,cluster2
watch -g "gcloud container fleet mesh describe | grep 'code: REVISION_READY'"
kubectl --context=cluster1 create namespace asm-ingress
kubectl --context=cluster1 label namespace asm-ingress istio-injection=enabled --overwrite
kubectl --context=cluster2 create namespace asm-ingress
kubectl --context=cluster2 label namespace asm-ingress istio-injection=enabled --overwrite
cat <<'EOF' > asm-ingress.yaml
apiVersion: v1
kind: Service
metadata:
  name: asm-ingressgateway
  namespace: asm-ingress
spec:
  type: LoadBalancer
  selector:
    asm: ingressgateway
  ports:
  - port: 80
    name: http
  - port: 443
    name: https
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: asm-ingressgateway
  namespace: asm-ingress
spec:
  selector:
    matchLabels:
      asm: ingressgateway
  template:
    metadata:
      annotations:
        # This is required to tell GKE Service Mesh to inject the gateway with the
        # required configuration.
        inject.istio.io/templates: gateway
      labels:
        asm: ingressgateway
    spec:
      containers:
      - name: istio-proxy
        image: auto # The image will automatically update each time the pod starts.
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: asm-ingressgateway-sds
  namespace: asm-ingress
rules:
- apiGroups: [""]
  resources: ["secrets"]
  verbs: ["get", "watch", "list"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: asm-ingressgateway-sds
  namespace: asm-ingress
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: Role
  name: asm-ingressgateway-sds
subjects:
- kind: ServiceAccount
  name: default
EOF

kubectl --context=cluster1 apply -f asm-ingress.yaml
kubectl --context=cluster2 apply -f asm-ingress.yaml
kubectl --context=cluster1 get pod,service -n asm-ingress
kubectl --context=cluster2 get pod,service -n asm-ingress
kubectl --context=cluster1 get pod,service -n asm-ingress
kubectl --context=cluster2 get pod,service -n asm-ingress
kubectl --context=cluster1 get pod,service -n asm-ingress
kubectl --context=cluster2 get pod,service -n asm-ingress
kubectl --context=cluster1 get pod,service -n asm-ingress
kubectl --context=cluster2 get pod,service -n asm-ingress
export CLOUDSHELL_IP=$(dig +short myip.opendns.com @resolver1.opendns.com)
export LAB_VM_IP=$(gcloud compute instances describe lab-setup --format='get(networkInterfaces[0].accessConfigs[0].natIP)' --zone=us-west1-a)
export NAT_REGION_1_IP_ADDR=$(gcloud compute addresses describe us-west1-nat-ip \
  --project=qwiklabs-gcp-00-373df7846157 \
  --region=us-west1 \
  --format='value(address)')
gcloud container clusters update cluster1   --zone=us-west1-a   --enable-master-authorized-networks   --master-authorized-networks $NAT_REGION_1_IP_ADDR/32,$CLOUDSHELL_IP/32,$LAB_VM_IP/32
gcloud container clusters update cluster2   --zone=us-west1-a   --enable-master-authorized-networks   --master-authorized-networks $NAT_REGION_1_IP_ADDR/32,$CLOUDSHELL_IP/32,$LAB_VM_IP/32
kubectl --context=cluster1 get pod,service -n asm-ingress
kubectl --context=cluster2 get pod,service -n asm-ingress
gcloud auth login
gcloud config set project qwiklabs-gcp-00-373df7846157
kubectl --context=cluster1 get pod,service -n asm-ingress
kubectl --context=cluster2 get pod,service -n asm-ingress
export KUBECONFIG=~/asm-kubeconfig
gcloud container clusters get-credentials cluster1 --zone us-west1-a
gcloud container clusters get-credentials cluster2 --zone us-west1-a
export CLOUDSHELL_IP=$(dig +short myip.opendns.com @resolver1.opendns.com)
export LAB_VM_IP=$(gcloud compute instances describe lab-setup \
--format='get(networkInterfaces[0].accessConfigs[0].natIP)' \
--zone=us-west1-a)
export NAT_REGION_1_IP_ADDR=$(gcloud compute addresses describe us-west1-nat-ip \
--project=qwiklabs-gcp-00-373df7846157 \
--region=us-west1 \
--format='value(address)')
echo $CLOUDSHELL_IP
echo $LAB_VM_IP
echo $NAT_REGION_1_IP_ADDR
gcloud container clusters update cluster1 --zone=us-west1-a --enable-master-authorized-networks --master-authorized-networks=$NAT_REGION_1_IP_ADDR/32,$CLOUDSHELL_IP/32,$LAB_VM_IP/32
gcloud container clusters update cluster2 --zone=us-west1-a --enable-master-authorized-networks --master-authorized-networks=$NAT_REGION_1_IP_ADDR/32,$CLOUDSHELL_IP/32,$LAB_VM_IP/32
kubectl --context=cluster1 get pod,service -n asm-ingress
kubectl --context=cluster2 get pod,service -n asm-ingress
gcloud container fleet mesh describe
kubectl --context=cluster1 get pod,service -n asm-ingress
kubectl --context=cluster2 get pod,service -n asm-ingress
kubectl --context=cluster1 delete pod -n asm-ingress --all
kubectl --context=cluster2 delete pod -n asm-ingress --all
kubectl --context=cluster1 get pod,service -n asm-ingress
kubectl --context=cluster2 get pod,service -n asm-ingress
kubectl --context=cluster1 get pod,service -n asm-ingress
kubectl --context=cluster2 get pod,service -n asm-ingress
git clone https://github.com/GoogleCloudPlatform/bank-of-anthos.git ${HOME}/bank-of-anthos
kubectl create --context=cluster1 namespace bank-of-anthos
kubectl label --context=cluster1 namespace bank-of-anthos istio-injection=enabled
kubectl create --context=cluster2 namespace bank-of-anthos
kubectl label --context=cluster2 namespace bank-of-anthos istio-injection=enabled
kubectl --context=cluster1 -n bank-of-anthos apply -f ${HOME}/bank-of-anthos/extras/jwt/jwt-secret.yaml
kubectl --context=cluster2 -n bank-of-anthos apply -f ${HOME}/bank-of-anthos/extras/jwt/jwt-secret.yaml
kubectl --context=cluster1 -n bank-of-anthos apply -f ${HOME}/bank-of-anthos/kubernetes-manifests
kubectl --context=cluster2 -n bank-of-anthos apply -f ${HOME}/bank-of-anthos/kubernetes-manifests
kubectl --context=cluster2 -n bank-of-anthos delete statefulset accounts-db
kubectl --context=cluster2 -n bank-of-anthos delete statefulset ledger-db
kubectl --context=cluster1 -n bank-of-anthos get pod
kubectl --context=cluster2 -n bank-of-anthos get pod
cat <<'EOF' > asm-vs-gateway.yaml
apiVersion: networking.istio.io/v1alpha3
kind: Gateway
metadata:
  name: asm-ingressgateway
  namespace: asm-ingress
spec:
  selector:
    asm: ingressgateway
  servers:
    - port:
        number: 80
        name: http
        protocol: HTTP
      hosts:
        - "*"
---
apiVersion: networking.istio.io/v1alpha3
kind: VirtualService
metadata:
  name: frontend
  namespace: bank-of-anthos
spec:
  hosts:
  - "*"
  gateways:
  - asm-ingress/asm-ingressgateway
  http:
  - route:
    - destination:
        host: frontend
        port:
          number: 80
EOF

kubectl --context=cluster1 apply -f asm-vs-gateway.yaml
kubectl --context=cluster2 apply -f asm-vs-gateway.yaml
kubectl --context cluster1 --namespace asm-ingress get svc asm-ingressgateway -o jsonpath='{.status.loadBalancer}' | grep "ingress"
kubectl --context cluster2 --namespace asm-ingress get svc asm-ingressgateway -o jsonpath='{.status.loadBalancer}' | grep "ingress"
gh auth login
echo "# Secure-Distributed-Services-with-GKE" >> README.md
git init
git add README.md .
git commit -m "Google Kubernetes Engine (GKE) clusters"
git branch -M main
git remote add origin https://github.com/abhishek-364/Secure-Distributed-Services-with-GKE.git
git push -u origin main
git config --global user.name "abhishek-364"
git config --global user.email "abhishek.dq.sharma@avanade.com"
git add .
git commit -m "Google Kubernetes Engine (GKE) clusters"
git branch -M main
git push -u origin main
cd ~
rm -rf .git
mkdir Secure-Distributed-Services-with-GKE
cd Secure-Distributed-Services-with-GKE
git init
echo "# Secure-Distributed-Services-with-GKE" > README.md
cat <<EOF > .gitignore
.config/
.kube/
.ssh/
*.json
*gcloud*
*token*
EOF

git add .
git commit -m "Google Kubernetes Engine (GKE) clusters"
git branch -M main
git remote add origin https://github.com/abhishek-364/Secure-Distributed-Services-with-GKE.git
git push -u origin main
cd ~/Secure-Distributed-Services-with-GKE
git status
