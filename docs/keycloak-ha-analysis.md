# Analisi installazione Keycloak HA su MicroK8s

Data analisi: 2026-12-30 (sola lettura, nessuna modifica applicata al cluster).

## Stato del cluster e risorse dei worker

- Cluster: MicroK8s `v1.37.4` HA (3 master + 3 worker).
- Label di scheduling sui worker: `node.kubernetes.io/microk8s-worker=microk8s-worker`.
- Risorse per singolo worker (`k8s-worker1`, `k8s-worker2`, `k8s-worker3`):
  - CPU: `2 vCPU`
  - RAM: `7.8 GiB` totali (`7.0-7.1 GiB` disponibili), swap disattiva
  - Disco: unico filesystem `/dev/vda1` da `96G` (`90-92G` liberi, 4-7% usato)
- StorageClass presente:
  - `microk8s-hostpath` (default, provisioner `microk8s.io/hostpath`, `ReclaimPolicy: Delete`, `WaitForFirstConsumer`, `AllowVolumeExpansion: false`)
  - Usa `/var/snap/microk8s/common/default-storage` (presente al momento solo su `k8s-worker3`).
- Addon MicroK8s disabilitati ma utili: `ingress`, `metallb`, `cert-manager`, `metrics-server`.
- Namespace presenti: solo quelli di sistema (`default`, `kube-system`, `kube-public`, `kube-node-lease`).

## Architettura consigliata (3 pod, 1 per worker)

Keycloak in HA non deve usare il DB embedded (H2). Il componente realmente stateful e' il database:

- **Keycloak**: 3 repliche (1 per worker), clustering Infinispan/JGroups tramite `DNS_PING` e Service headless (`keycloak-discovery`) per sessioni e cache in memoria.
- **PostgreSQL HA**: 3 istanze (1 primary + 2 standby, 1 per worker) gestite da un operator come **CloudNativePG (CNPG)** con replica continua e failover automatico.
- **Volumi locali sui worker**:
  - PostgreSQL HA: 3 PVC/PV locali separati (uno su ogni worker), necessari per continuita' e failover.
  - Keycloak: i dati applicativi stanno nel DB; un volume locale serve solo per temi custom, provider/JAR o file locali.

## Percorso consigliato su disco dei worker

- `/srv/storage/postgresql` (per le 3 istanze PostgreSQL HA)
- `/srv/storage/keycloak` (opzionale, per temi/provider/file locali)

Motivazioni rispetto a `/var/snap/microk8s/common/default-storage`:
1. Sopravvive a reset o reinstallazioni dello snap MicroK8s (`snap remove --purge microk8s` rimuove `/var/snap/microk8s`).
2. Standard FHS Ubuntu per dati dei servizi.
3. Con PV di tipo `local` (o StorageClass dedicata) e `ReclaimPolicy: Retain` + `WaitForFirstConsumer`, i dati restano su disco anche se si cancella una PVC (a differenza di `microk8s-hostpath` che usa `Delete`).
4. Usa direttamente lo spazio libero di `/dev/vda1` (`90-92G` per worker); se in futuro verra' aggiunto un disco dati dedicato, bastera' montarlo su `/srv/storage`.
5. Permessi: pre-creare le directory sui 3 worker con UID/GID dei container non-root (`uid 1000` per Keycloak, `uid 26` per CloudNativePG).

## Scheduling e continuita' operativa

Applicare sia a Keycloak sia a PostgreSQL:
- `nodeSelector`: `node.kubernetes.io/microk8s-worker: microk8s-worker` (esclude i 3 master)
- `podAntiAffinity` (`requiredDuringSchedulingIgnoredDuringExecution`) con `topologyKey: kubernetes.io/hostname` (1 pod per worker)
- `PodDisruptionBudget`: `minAvailable: 2`

## Dimensionamento stimato per worker

- Sistema + MicroK8s + Calico + Ingress: `~1.0-1.5 GiB` RAM
- 1 pod Keycloak (JVM heap es. `-Xms512m -Xmx1024m`): `500m-1000m` CPU, `1.0-1.5 GiB` RAM
- 1 pod PostgreSQL HA: `500m` CPU, `1.0-1.5 GiB` RAM, disco locale `10-20 GiB`
- Totale stimato: `~3.0-4.5 GiB` RAM su `7.8 GiB` (sostenibile con `requests`/`limits` espliciti).

## Rete, esposizione, TLS e sicurezza

- Addon MicroK8s da abilitare: `ingress`, `metallb` (con range IP libero nella subnet `192.168.1.x`) oppure NodePort + reverse proxy esterno, `cert-manager` (o certificato TLS aziendale come Secret).
- Parametri Keycloak cluster:
  - `KC_CACHE=ispn`, `KC_CACHE_STACK=kubernetes`
  - `JAVA_OPTS_APPEND="-Djgroups.dns.query=keycloak-discovery.keycloak.svc.cluster.local"`
  - `KC_HOSTNAME` e `KC_PROXY_HEADERS=xforwarded` (se TLS termina su Ingress)
  - Credenziali admin e DB solo in Kubernetes `Secret` (nessun secret hardcoded).
- Backup: prevedere backup esterno schedulato del DB (`pg_dump` / Barman verso S3, MinIO, NFS o host esterno) per proteggersi da guasti hardware dei dischi locali.

## Decisioni aperte prima dell'implementazione

1. Modalita' di deploy: Keycloak Operator o Helm/manifest + CloudNativePG.
2. Esposizione e dominio: MetalLB + Ingress + cert-manager (con range IP libero e hostname) vs proxy esterno.
3. Dimensione PVC PostgreSQL (es. `10Gi` o `20Gi` per worker) e destinazione dei backup.
