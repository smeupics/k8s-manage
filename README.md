# k8s-manage

Playbook Ansible per gestire il ciclo di vita del cluster Kubernetes sui nodi in `hosts.ini` (Ubuntu 24.04.2 LTS, 3 master + 3 worker).

## Topologia (`hosts.ini`)

| Ruolo | Alias inventario | Hostname SO | IP |
|-------|------------------|-------------|----|
| Master | `master01` | `k8s-master1` | `192.168.1.22` |
| Master | `master02` | `k8s-master2` | `192.168.1.31` |
| Master | `master03` | `k8s-master3` | `192.168.1.30` |
| Worker | `worker01` | `k8s-worker1` | `192.168.1.25` |
| Worker | `worker02` | `k8s-worker2` | `192.168.1.26` |
| Worker | `worker03` | `k8s-worker3` | `192.168.1.35` |

Nota: i nodi si registrano in Kubernetes con l'hostname del SO (`ansible_hostname | lower`), non con l'alias dell'inventario.

## Playbook disponibili

- `deploy-k8s.yml`: deploy cluster kubeadm legacy (v1.31 + containerd + kube-vip + Cilium).
- `deploy-proxy.yml`: reverse proxy TCP Nginx locale su `:8443` (legacy, punta a `192.168.1.10:6443`).
- `reset-k8s.yml`: distruzione completa del cluster kubeadm e ripristino del SO pulito su master e worker.
- `verify-clean.yml`: verifica in sola lettura che il SO sia pulito dopo `reset-k8s.yml`.
- `deploy-microk8s.yml`: installazione cluster Canonical MicroK8s HA (`1.37/stable`, dqlite su 3 master, 3 worker con `--worker`).
- `verify-microk8s.yml`: verifica in sola lettura di snap, servizi, nodi `Ready`, stato HA e pod `kube-system`.

## Workflow rapido

### 1. Pulizia completa cluster kubeadm

```bash
# Interattivo (chiede conferma YES)
ansible-playbook -i hosts.ini reset-k8s.yml

# Non interattivo con reboot finale consigliato
ansible-playbook -i hosts.ini reset-k8s.yml -e confirm_reset=YES -e reboot_after_cleanup=true

# Verifica post-pulizia (sola lettura)
ansible-playbook -i hosts.ini verify-clean.yml
```

Opzioni extra per `reset-k8s.yml`:
- `-e remove_extra_packages=false` (mantiene `conntrack` e `socat`)
- `-e restore_swap=false` (lascia swap disattiva)
- `-e flush_iptables=false` (non svuota iptables/ip6tables)

### 2. Deploy Canonical MicroK8s HA

Controllare prima l'ultima versione stable disponibile:

```bash
ansible master01 -i hosts.ini -m shell -a "snap info microk8s"
```

Eseguire deploy e verifica:

```bash
ansible-playbook -i hosts.ini deploy-microk8s.yml
ansible-playbook -i hosts.ini verify-microk8s.yml
```

Opzioni extra per `deploy-microk8s.yml`:
- `-e microk8s_channel=1.37/stable` (default: ultima stable verificata `v1.37.4`)
- `-e microk8s_metallb_range=192.168.1.200-192.168.1.220` (abilita MetalLB opzionalmente)
- `-e microk8s_wait_timeout=300`

### 3. Sincronizzare `kubeconfig` sul bastion

`deploy-microk8s.yml` esporta il kubeconfig in `/home/icsadmin/.kube/config` su `master01`. Per usarlo dal bastion (`192.168.1.22:16443`):

```bash
cp ~/.kube/config ~/.kube/config.bak 2>/dev/null || true
ansible master01 -i hosts.ini -b -m fetch -a "src=/home/icsadmin/.kube/config dest=/home/icsadmin/.kube/config flat=yes"
chmod 600 ~/.kube/config
kubectl cluster-info
kubectl get nodes -o wide
```

## Analisi salvate

- `docs/keycloak-ha-analysis.md`: requisiti e architettura per Keycloak HA (3 pod, 1 per worker) con PostgreSQL HA e storage locale su `/srv/storage/`.

## Stato verificato (2026-12-30)

- Cluster attivo: MicroK8s `v1.37.4` (`1.37/stable`), `high-availability: yes`, `containerd://2.4.3`, tutti i 6 nodi `Ready`.
- Addon abilitati: `dns`, `ha-cluster`, `helm`, `helm3`, `hostpath-storage`, `storage`.
- Repository remoto GitHub: `https://github.com/smeupics/k8s-manage.git`.
