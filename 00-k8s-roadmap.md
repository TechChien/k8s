# K8s 學習路線：Multipass 自建叢集 → 1 年經驗 K8s 工程師

Status: active

## 目前進度

> 每次學習後更新此區塊，作為進度的唯一權威來源（換 agent session 時，先讀這裡再繼續）。

- **目前所在**：Phase 0 Day 2 驗收題已訂正（3✅ 3⚠️ 1❌；教材的「你的預測」欄未填）。Day 3 已訂正（22 小題 11✅ 9⚠️ 2❌），`~/node-check.sh` 已修正並驗證（`exit=1`）。Day 4 已訂正（19 小題 13✅ 5⚠️ 1❌，預測 8/9）。Day 5 驗收題已訂正（15 小題 8✅ 4⚠️ 3❌，預測 5/6）。✅ Day 5 實作完成：`cluster/mk-nodes.sh` 建好 `cp1`（10.97.0.11）、`w1`（.21）、`w2`（.22），三台 `node-check.sh` 都是 `failed: 0`，`w1` 重開機後固定 IP 仍在。Day 6 驗收題已訂正（11 小題 6✅ 3⚠️ 2❌；「再試一次」3 題 0✅ 2⚠️ 1❌），`hello:v1`（20.3MB）已確認在**外出那台 PC** 的 `lab`；原本那台要用時，從 Docker Hub 下載（是否已 push 待確認）或照 Day 6 教材重建。Phase 0 複測已訂正（35 小題 20✅ 9⚠️ 6❌，★ 題 Q4a、Q13c 是 ❌，**未通過**）。補考已訂正（15 小題 8✅ 5⚠️ 2❌，★ Q3 是 ❌，**未通過**）。**進行中：Phase 0 第二次補考（剩 7 小題）**，先做 [[2026-12-30-phase0-makeup-correction]] 的三個實驗再作答，通過標準 6 題且 ★ 題沒有 ❌，通過就進 Phase 1。實作用的 VM `lab` 已建好（HCS driver、Ubuntu 24.04、2C/2G/10G、cgroup v2）；這台 PC 的 `lab` 也已裝 Docker 29.1.3（2026-12-30，`docker.io` + `docker-buildx`）
- **Phase 0 調整**：網路基礎比預期好，Phase 0 從 2 週縮短為約 6 天（Day 2 Container → Day 3 Linux+Bash → Day 4 NAT/DNS → Day 5 Multipass 環境 → Day 6 Dockerfile+複測），詳見 [[2026-12-21-day1-phase0-correction#結論：Phase 0 調整]]
- **已完成 Phase**：（無）
- **弱點清單**：
  - **【複測後最優先，2026-12-30】寫完沒執行**：複測 35 題沒有一題標「已執行」，Q1b/Q3a/Q4a/Q14b 執行一次就會發現。補考的指令題要求貼輸出
  - **【補考後只剩這些，2026-12-30】**：`2>&1` 寫成 `2&>1`（`bash -n` 抓不到，要實際執行）；`lsof +aL1` 要接掛載點，`rm` 只刪檔名；刪除時的 137 是 container runtime 送的，死因看 `Last State` 的 `Reason`；`CrashLoopBackOff` 與重啟次數的算法；`1/FAILURE` 的理由。補考中有貼輸出的 6 小題全對
  - **【複測時的錯，部分已在補考補上】**：`1/FAILURE` 是程式有跑起來；`journalctl -u`（service）和 `-k`（kernel）；`for` 少 `do`、`2>&1` 寫成 `2&>1`；已刪除但還開著的檔案；container 自己結束會在同一個 Pod 重啟（`CrashLoopBackOff`）；137 要答「誰送的」；`dig` 查的是 `db.`；`sysctl -w` 要重新讀值；quorum 公式和容錯公式分不清；冪等的理由是「可以重跑」
  - **【複測已補上】**：`statistic` 機率、ClusterIP ping 不通的理由、`if` 沒有 `else` 回傳 0、`cpu.stat` 是證據、重開機後 IP 換了、hosts 模板的原因（下面的舊紀錄保留作對照）
  - **「為什麼」漏答或答錯（Day 5 Q1a/Q2a/Q4a/Q7b）**：知道怎麼做，但說不出原因；重開機後連不到，原因是 DHCP 換了 IP，不是「還沒起來」
  - **照規則逐步計算（Day 4 Q5a）**：`statistic` 的機率只寫 1/3，沒算出第二條是 1/2（第 i 條 = 1 ÷ 剩下的後端數）
  - **結論對、理由錯（Day 4 Q4a）**：ClusterIP ping 不通是因為規則只處理 clusterIP + port，不是 DNAT 有問題
  - **`dig` 不套用 `search`（Day 4 Q7c）**：在 Pod 裡查 Service 要用 `dig +search` 或 `getent`
  - **exit code 與 Bash 語法**：`if` 沒有 `else` 時回傳 0，導致檢查 script 永遠成功；`for` 的 `do` 寫成 `then`
  - **寫完沒執行、沒對照預期**：Day 3 有三個錯執行一次就會發現；Day 5 Q5 漏掉 `# cloud-config` 多一個空格，跑 `cloud-init schema` 就會發現；Day 6 Q2b、Q3b 各 run 一次就會發現
  - **已刪除但還開著的檔案**：`df` / `du` 對不上的原因、`lsof +aL1`
  - **設定和證據分不清**：`cpu.max` 是上限，`cpu.stat` 的 `nr_throttled` 才證明有被限速；`sysctl -w` 沒加 `sudo` 時雖有一行 `permission denied`，仍印出新值並回傳 0，要重新讀值（Day 4 Q3b）；137 要看 `Reason` 和 `journalctl -k` 才知道是不是 OOM
  - **題目後半段漏答**：第一層答對，但「用什麼指令、哪個欄位、怎麼修」沒答完整（Day 2 Q2/Q3/Q5/Q6，排入 Day 6 複測；Day 3 的 Q1c/Q4/Q5c/Q6a/TODO 5、Day 4 的 Q3b/Q4a/Q5a/Q7c、Day 5 的 Q1a/Q2a/Q4a/Q5/Q7b 也一併複測）
  - **精確指令或名詞記不牢**（跟 SD 課程同一個弱點）：`journal` → `journalctl -u`、`resolve.conf` → `resolv.conf`、`nginx -d`、NAT 的 T 是 Translation
  - **用直覺推論卻寫得像確定的答案**：F2 把「3 台壞 1 台」線性外推成「4 台壞 2 台」。可以用公式算的題目，先寫公式再代數字
  - **`exec` 放錯位置（Day 6 Q2b/Q3b）**：`exec` 是 shell 內建指令，要寫在 `start.sh` 的最後一行（`exec /app`），不能放進 `["..."]`；exec form 是 JSON，要用雙引號。**再試一次 Q1 又出現**：JSON 寫錯就改成 shell form `CMD python app.py`，python 不是 PID 1（實測 stop 12.5 秒、137）；要修的是引號。script 只有最後一行 `exec`，前面加 `set -e`
  - **build 成功不代表能執行（Day 6 Q1b）**：build 不檢查 `ENTRYPOINT` 的檔案存不存在，要 `docker run` 一次
- **已確認的好習慣**：不會就誠實寫「不知道」或標「我猜」；網路基礎紮實（CIDR、跨子網路要路由、L4/L7）。**已補上**：namespace / cgroup 的用途、OOM 是 kernel 殺的（Day 2 驗收）；`journalctl -u`、swap 持久化（Day 3 驗收）；SNAT/DNAT、Pod 被刪除是「取代」不是「重啟」、kube-proxy 的角色（Day 4 驗收）；Bash 迴圈與 script、設定持久化、cloud-init 基本用法（Day 5 驗收）；multi-stage 的 `COPY --from` 與目的、cache 順序、用 `OOMKilled` 分辨 137（Day 6 驗收）
- **每日記錄**：[[2026-12-21-day1-phase0-selfcheck]]（題目）→ [[2026-12-21-day1-phase0-correction]]（訂正）；[[2026-12-23-day2-container-internals]]（教材+作答）→ [[2026-12-27-day2-correction]]（訂正）；[[2026-12-27-day3-linux-bash]]（教材+作答）→ [[2026-12-28-day3-correction]]（訂正）；[[2026-12-28-day4-nat-dns]]（教材+作答）→ [[2026-12-28-day4-correction]]（訂正）；[[2026-12-28-day5-multipass-cloud-init]]（教材+作答）→ [[2026-12-29-day5-correction]]（訂正）；[[2026-12-29-day6-dockerfile]]（教材+作答）→ [[2026-12-30-day6-correction]]（訂正）；[[2026-12-29-phase0-retest]]（複測卷）→ [[2026-12-30-phase0-retest-correction]]（訂正＋補考）→ [[2026-12-30-phase0-makeup-correction]]（補考訂正＋第二次補考）；環境：[[2026-12-21-multipass-storage-d-drive]]（Multipass 改存 D:）、[[2026-12-21-multipass-hcs-driver]]（driver 改為 HCS，網路與儲存已實測；VM 重開機會換 IP，固定 IP 的做法見 Day 5）
- **最後更新**：2026-12-30

---

## 1. 目標定義：「1 年經驗 K8s 工程師」到底要會什麼

用「能獨立完成的工作」來定義，而不是「看過哪些名詞」：

| 能力 | 驗收方式（在自己的 multipass 叢集做得到） |
|---|---|
| 從零建叢集 | 用 kubeadm 建 1 control-plane + 2 worker，不看筆記 30 分鐘內完成 |
| 部署應用 | 用 Deployment/Service/Ingress/ConfigMap/Secret 部署一個前後端 + DB 的應用 |
| 排錯 | Pod `CrashLoopBackOff` / `Pending` / `ImagePullBackOff`、Service 打不通、DNS 解析失敗、Node `NotReady`，都能 15 分鐘內找到根因 |
| 網路 | 說得出封包從 Ingress → Service → Pod 怎麼走（kube-proxy/iptables、CNI、CoreDNS），會寫 NetworkPolicy |
| 儲存 | 會用 PV/PVC/StorageClass，跑一個有狀態服務（StatefulSet）並驗證資料在 Pod 重建後還在 |
| 維運 | etcd 備份/還原、kubeadm 升級叢集版本、drain/cordon node、憑證過期處理 |
| 安全 | RBAC（Role/ClusterRole/Binding）、ServiceAccount、Pod Security Admission、Secret 管理 |
| 可觀測性 | metrics-server + HPA、Prometheus/Grafana 看指標、集中收 log |
| 交付 | 用 Helm、Kustomize 打包；用 Argo CD 做 GitOps 部署；CI 自動 build image |
| 證照（業界的參考標準） | **CKA**（必拿），CKAD（加分），之後可再考 CKS |

> CKA 大致等於「1 年經驗維運型 K8s 工程師」的業界門檻；上表的交付和可觀測性部分，是 CKA 不考、但實際工作一定會用到的。

---

## 2. 必備知識（開始碰 K8s 之前）

每項都附「自我檢測」。全部答得出來再進 Phase 1；答不出來的那項就是 Phase 0 要補的。

### 2.1 Linux（最重要，K8s 排錯 80% 是 Linux 排錯）
- 檔案系統、權限（chmod/chown）、使用者
- 程序管理：`ps`、`top`、`kill`、signal（SIGTERM vs SIGKILL，跟 Pod graceful shutdown 直接相關）
- **systemd**：`systemctl`、`journalctl -u kubelet`（kubelet/containerd 都是 systemd service）
- 套件管理（apt）、ssh、文字處理（grep/awk/sed/less）
- swap、kernel module（`modprobe`）、sysctl
- **自我檢測**：kubelet 啟動失敗，你會用哪兩個指令看原因？為什麼 kubeadm 預設要求關閉 swap？

### 2.2 網路（第二重要，K8s 最難的部分）
- OSI/TCP-IP、TCP vs UDP、port
- IP、**CIDR/子網路**（Pod CIDR 和 Service CIDR 不能跟節點網段重疊）
- 路由表（`ip route`）、**NAT**、bridge、veth pair
- **DNS**（A record、search domain、`/etc/resolv.conf`）
- iptables 基本概念（kube-proxy 預設用它做 Service 轉發）
- L4 vs L7 Load Balancer、HTTP、TLS 憑證
- **自我檢測**：`10.244.0.0/16` 有幾個 IP？Pod 裡 `curl my-svc` 時，DNS 會依序查哪些名字？

### 2.3 Container（K8s 管的就是 container）
- container 的本質 = Linux **namespace**（隔離）+ **cgroup**（資源限制）
- image layer、Dockerfile、multi-stage build、registry
- Docker vs containerd vs CRI-O；**K8s 1.24 起已移除 dockershim**，節點上用 containerd，除錯用 `crictl` 而非 `docker`
- **自我檢測**：寫一個 multi-stage Dockerfile 把 Go/Node app build 成小 image；說明 container 被 OOMKilled 是哪個機制觸發的

### 2.4 虛擬化與 Multipass（你的實驗環境）
- VM 網路模式：**NAT vs Bridged vs Host-only**（下方「環境注意事項」直接用到）
- cloud-init（用來自動化 VM 初始化）
- **自我檢測**：為什麼兩台都只有 NAT 網卡的 VirtualBox VM 不能互連？

### 2.5 工具與格式
- **YAML**（縮排、list vs map、多文件 `---`）
- Git（GitOps 會用到）
- Bash script（自動化建叢集）
- 讀得懂 Go 或 Python（看 operator/工具原始碼時用到，不需精通）

### 2.6 分散式系統概念（你已在 SD 課程學過，可直接複用）
- **desired state + reconciliation loop**（K8s controller 的核心思想）
- etcd = 用 Raft 共識的 key-value store → 為何 control plane 要奇數台
- health check、rolling update、horizontal scaling

---

## 3. 環境注意事項（你這台機器的實際狀況，2026-12-21 檢查，同日更新）

| 項目 | 現況 | 影響/建議 |
|---|---|---|
| RAM / CPU | 23.9 GB / 12 logical cores | 足夠跑 3 台 VM（CP 2C/2-4G、worker 2C/3-4G 各一）|
| 磁碟 | Multipass 已改存 **D:**（剩約 343 GB），見 [[2026-12-21-multipass-storage-d-drive]] | ✅ 空間不再是瓶頸 |
| Multipass | **1.17.2**，driver 已改為 **hcs** | VirtualBox driver 在 1.17 已棄用、1.18 移除；HCS 支援 Win10 Home。見 [[2026-12-21-multipass-hcs-driver]] |
| 既有 VM | 無（`chipper-cub` 已刪除） | |
| Docker Desktop | **沒有安裝**（2026-12-29 更正），Windows 也沒有 kubectl | Dockerfile 在 `lab` 裡用 `docker.io` 練習；Phase 1 要另外在 Windows 安裝 kubectl |

### （已不適用，留作對照）VirtualBox driver 的兩個網路坑

> 2026-12-21 改用 HCS driver 並實測後，**下面兩個問題都不存在了**：每台 VM 只有一張網卡（`10.97.0.0/24`），VM 之間、Windows 和 VM 之間都能直接互通。
>
> **取而代之的新問題：VM 重開機後 IP 會變**，kubeadm 叢集會因此壞掉。解法是保留 DHCP、多加一個固定 IP，詳見 [[2026-12-28-day5-multipass-cloud-init]]。Phase 1 要用 `--apiserver-advertise-address` 和 `--node-ip` 指定固定 IP。
1. **VM 之間預設不通**：VirtualBox driver 下，每台 VM 預設只有 NAT 網卡（每台都是 `10.0.2.15`），彼此連不到 → 需要加第二張網卡（`multipass networks` 列出可用的 adapter，`multipass launch --network <name>` 加上 bridged 網卡；或用 VirtualBox host-only 網卡）。
2. **kubeadm 會選錯 IP**：VM 有兩張網卡時，kubeadm/kubelet 預設會選到 NAT 那張（`10.0.2.15`），導致每個 node 的 IP 都一樣 → 必須明確指定：
   - `kubeadm init --apiserver-advertise-address=<第二張網卡 IP>`
   - kubelet 設 `--node-ip=<第二張網卡 IP>`（寫在 `/etc/default/kubelet` 的 `KUBELET_EXTRA_ARGS`）

> 把這兩個問題排除，本身就是很好的網路實戰練習（對應 2.2、2.4）。

---

## 4. 學習路線（假設每天 1.5–2 小時，約 16 週）

### Phase 0：補必備知識（W1–2）
- 依第 2 節自我檢測結果補缺口
- 實作：在一台 multipass VM 裡手動用 `unshare`/cgroup 體驗 namespace 隔離；寫 Dockerfile build 自己的 image 推到 Docker Hub
- 產出：一個你自己寫的小 app（之後整個課程都用它部署）

### Phase 1：用 Multipass + kubeadm 建叢集（W3）
- 3 台 VM：`cp1`（2C/2-4G/15G）、`w1`、`w2`（2C/3-4G/15G）
- 步驟：關 swap → 開啟 `net.ipv4.ip_forward`（2026-12-27 查證：官方 Container Runtimes 頁目前只要求這項；`overlay`、`br_netfilter` 是否需要，依選用的 CNI 文件確認） → 裝 containerd（`SystemdCgroup = true`）→ 從 `pkgs.k8s.io` 裝 kubeadm/kubelet/kubectl → `kubeadm init` → 裝 CNI（Calico 或 Cilium）→ `kubeadm join`
- 把 kubeconfig 複製到 Windows，用本機 kubectl 操作
- **重複建 3 次**，第 3 次改用 cloud-init + script 自動化
- 驗收：講得出每個 control plane 元件的角色（kube-apiserver、etcd、scheduler、controller-manager、kubelet、kube-proxy、CoreDNS）
- 延伸（之後再做）：Kubernetes The Hard Way（不用 kubeadm，手動發憑證）

### Phase 2：核心物件（W4–6）
- Pod、ReplicaSet、Deployment（rolling update / rollback）、Namespace、Label/Selector
- Service（ClusterIP / NodePort / LoadBalancer / Headless）
- ConfigMap、Secret、環境變數、volume mount
- Probe（liveness / readiness / startup）、resources requests/limits、QoS class
- Job、CronJob、DaemonSet、StatefulSet
- Scheduling：nodeSelector、affinity/anti-affinity、taint/toleration
- 驗收：把 Phase 0 的 app + 一個 DB 部署上去，故意改壞再修好

### Phase 3：網路（W7–8）—— 最花時間，也最能和別人拉開差距
- CNI 原理（Pod 的 IP 從哪來、跨節點怎麼通）
- kube-proxy 與 iptables 規則（`iptables-save | grep <svc>` 實際看）
- CoreDNS 解析流程
- **MetalLB**：讓地端/multipass 叢集也能用 `type: LoadBalancer`
- Ingress（ingress-nginx）→ **Gateway API**（新標準，要跟上）
- NetworkPolicy（需要支援的 CNI，如 Calico/Cilium）
- TLS：cert-manager 自簽憑證

### Phase 4：儲存（W9）
- Volume、PV、PVC、StorageClass、access mode、reclaim policy
- local-path-provisioner（動態佈建）
- 另開一台 multipass VM 當 NFS server，接上 NFS CSI driver
- StatefulSet + volumeClaimTemplates 跑 PostgreSQL，驗證資料持久化

### Phase 5：安全與叢集維運（W10–11）
- RBAC、ServiceAccount、kubeconfig 與使用者認證（憑證）
- Pod Security Admission、securityContext
- **etcd 備份/還原**（`etcdctl snapshot save/restore`）—— CKA 必考
- **kubeadm 升級**（一次升一個 minor 版本）—— CKA 必考
- node 維護：cordon / drain / uncordon
- 憑證：`kubeadm certs check-expiration` / renew

### Phase 6：可觀測性與排錯（W12–13）
- metrics-server → HPA（自動擴縮）；了解 VPA 的用途
- kube-prometheus-stack（Prometheus + Grafana + Alertmanager）—— 注意這套很吃記憶體，worker 建議 4G
- Log：Loki + Promtail（或 Fluent Bit）
- **排錯演練（break-fix）**：請 agent 隨機弄壞叢集（停 kubelet、改壞 CNI、刪 CoreDNS、填錯 image、改壞 static pod manifest），你計時修好
- 標準排錯流程：`get` → `describe` → `logs`（含 `--previous`）→ `events` → node 上的 `journalctl` / `crictl`

### Phase 7：應用交付（W14–15）
- Helm（使用別人的 chart + 寫自己的 chart）
- Kustomize（overlay 管理 dev/prod）
- GitOps：Argo CD 監看 Git repo 自動同步
- CI：GitHub Actions build image → push registry → 更新 manifest → Argo CD 部署
- 進階概念認識：Operator / CRD（至少會用，知道 controller 怎麼運作）

### Phase 8：總結專案 + CKA（W16+）
- **Capstone**：在 multipass 叢集上完整跑一個專案 —— 多服務 app + DB（StatefulSet）+ Ingress/TLS + HPA + 監控告警 + GitOps 部署 + etcd 定期備份；寫成 README 放 GitHub（履歷用）
- CKA 衝刺：用官方文件（考試可查 kubernetes.io）練習；考試報名附的 killer.sh 模擬考做 2 次
- 練 kubectl 速度：`kubectl run/create ... --dry-run=client -o yaml` 生成 YAML、`kubectl explain`、alias `k`

---

## 5. 參考資源

- Kubernetes 官方文件：https://kubernetes.io/docs/
- kubeadm 建叢集：https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/create-cluster-kubeadm/
- kubectl Quick Reference：https://kubernetes.io/docs/reference/kubectl/quick-reference/
- Multipass 文件：https://documentation.ubuntu.com/multipass/
- Kubernetes The Hard Way：https://github.com/kelseyhightower/kubernetes-the-hard-way
- CKA 考試：https://training.linuxfoundation.org/certification/certified-kubernetes-administrator-cka/

> 教學規範（沿用 SD 課程做法）：每次教新概念前，先抓取官方文件原文再整理，並在筆記結尾附上來源連結；版本相關細節（例如套件 repo 路徑、CNI 安裝指令）一律以抓到的最新官方文件為準。
