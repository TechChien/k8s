# Day 1 — Phase 0 自我檢測：訂正

日期：2026-12-21
題目：[[2026-12-21-day1-phase0-selfcheck]]
路線圖：[[00-k8s-roadmap]]

判定標記：✅ 正確　⚠️ 方向對，但不完整或有錯　❌ 不會或錯誤

---

## 總覽

| 區塊 | 題目 | 結果 | 評估 |
|---|---|---|---|
| A. Linux | A1 ⚠️ A2 ✅ A3 ❌ A4 ⚠️ | 1✅ 2⚠️ 1❌ | 觀念對，但指令記不精確 |
| B. 網路 | B1 ✅ B2 ✅ B3 ⚠️ B4 ⚠️ B5 ✅ B6 ⚠️ | 3✅ 3⚠️ | **最強的區塊**，只差 SNAT/DNAT |
| C. Container | C1 ❌ C2 ⚠️ C3 ⚠️ C4 ✅ | 1✅ 2⚠️ 1❌ | **最大缺口**：container 底層原理 |
| D. 虛擬化 | D1 ⚠️ D2 ❌ | 1⚠️ 1❌ | Bridged/Host-only 對，NAT 隔離原因與 cloud-init 要補 |
| E. 工具 | E1 ✅ E2 ❌ | 1✅ 1❌ | YAML 沒問題，Bash 迴圈要補 |
| F. 分散式 | F1 ✅ F2 ⚠️ | 1✅ 1⚠️ | quorum 公式要記 |
| **合計** | 20 題 | **7✅ 9⚠️ 4❌** | |

### 觀察到的模式

1. **方向對，但「精確的字」不對**：`journal` → `journalctl -u`、`resolve.conf` → `resolv.conf`、Network Address ~~Transfer~~ Translation、`nginx -d`（沒有這個參數）。這跟 SD 課程裡「exact primitive 掌握不牢」是同一個弱點。K8s 工作需要一字不差地打出指令，CKA 考試也是實機操作。
2. **好習慣**：不會的題目都誠實寫「不知道」（A3、C1、D2、E2），F1 也自己標了「我猜」。請繼續保持。
3. **要注意的情況**：C3（「docker engine 殺的」）和 F2（「4 台能壞 2 台」）是**用直覺推論，卻寫得像確定的答案**。F2 是把「3 台壞 1 台」線性外推，沒有用 quorum 公式算。以後遇到可以用公式算的題目，先寫公式再代數字。
4. **Container 底層原理是最大缺口，也最優先**：K8s 管理的單位就是 container。OOMKilled、資源限制、Pod 網路，最後都回到 namespace 和 cgroup。

---

## A. Linux

### A1 ⚠️ kubelet 啟動失敗：看狀態和 log

> 你的答案：systemctl status , journal

- 狀態：`systemctl status kubelet` ✅
- Log：指令是 **`journalctl -u kubelet`**，不是 `journal`。`-u` 用來篩選指定 systemd unit 的訊息。
- 常用組合：
  ```bash
  systemctl status kubelet          # 狀態，以及最後幾行 log
  journalctl -u kubelet -f          # 即時追蹤
  journalctl -u kubelet --since "10 min ago"
  journalctl -xeu kubelet           # 跳到最後並附上說明（排錯最常用）
  ```
- 和 K8s 的關係：node 出現 `NotReady` 時，排錯幾乎都從這兩個指令開始。

來源：journalctl(1) — FILTERING OPTIONS `-u`, https://man7.org/linux/man-pages/man1/journalctl.1.html

### A2 ✅ `kill` 和 `kill -9`

> 你的答案：kill -9 強制中止，kill 送 TERM signal，kill 有機會做清理

正確。補充兩點：
- SIGTERM（15）**可以被程式攔截**並做清理；SIGKILL（9）**無法攔截**，由 kernel 直接終止程序。
- **K8s 刪除 Pod 的流程就是這兩個 signal 的組合**：kubelet 先讓 container runtime 對每個 container 的 PID 1 送 **SIGTERM**，等待 grace period（預設 **30 秒**，`terminationGracePeriodSeconds`），時間到還沒結束的程序再送 **SIGKILL**。
  → 所以應用程式要處理 SIGTERM，才能做到 graceful shutdown。

來源：Kubernetes — Termination of Pods > Pod Termination Flow, https://kubernetes.io/docs/concepts/workloads/pods/pod-termination/

### A3 ❌ 關閉 swap

> 你的答案：不知道

```bash
sudo swapoff -a                       # 立刻關閉（重開機後會恢復）
sudo sed -i '/^[^#].*\sswap\s/ s/^/#/' /etc/fstab   # 註解掉 fstab 裡的 swap 那一行，重開機後也保持關閉
swapon --show                         # 驗證：沒有輸出就代表已經沒有 swap
free -h                               # Swap 那一列應該是 0
```

> **更正（2026-12-27）**：原本寫 `/ swap /`，遇到用 tab 分隔的 fstab 會完全沒作用，也不會報錯。已改用 `\s`，D2 的 cloud-init 範例也一併更正。實測見 [[2026-12-27-day3-linux-bash]] 實驗 2。

- `/etc/fstab` 是開機時要掛載哪些檔案系統的設定檔，swap 也寫在裡面。有些系統用 systemd swap unit 管理，要改那裡。
- **版本更新（官方文件 v1.38）**：kubelet 的**預設行為**是偵測到 swap 就啟動失敗，所以 swap 要「關掉」或「讓 kubelet 容忍」二選一。容忍的做法是在 kubelet 設定加 `failSwapOn: false`，但即使這樣，workload 預設也用不到 swap（`swapBehavior` 預設為 `NoSwap`）。
  → 學習階段直接關掉 swap 最單純，Phase 1 就這樣做。

來源：Kubernetes — Installing kubeadm > Swap configuration（v1.38），https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/install-kubeadm/

### A4 ⚠️ 磁碟滿了，找出佔最多空間的目錄

> 你的答案：du

方向對，但只寫了指令名稱。標準流程分兩步：
```bash
df -h                                    # 1. 先確認是哪個檔案系統（掛載點）滿了
sudo du -xh --max-depth=1 /var | sort -h # 2. 再往下一層一層找大目錄（-x 只看同一個檔案系統）
```
- 和 K8s 的關係：node 磁碟不夠時，kubelet 會回報 **DiskPressure** 並開始驅逐（evict）Pod。最常塞滿的是 `/var/lib/containerd`（image）和 `/var/log`。

來源：`man df`、`man du`（在 VM 裡可以直接查）

---

## B. 網路

### B1 ✅ CIDR

> 你的答案：65536，10.244.1.0/24 在範圍內

正確。`/16` 代表前 16 bit 固定，剩下 32−16=16 bit → 2¹⁶ = 65536 個位址，範圍是 `10.244.0.0`～`10.244.255.255`，所以 `10.244.1.0/24`（256 個）在裡面。
- 和 K8s 的關係：常見 CNI（例如 Flannel）用 `10.244.0.0/16` 當作整個叢集的 Pod CIDR，再切成每個 node 各一個 `/24`。正是這題的結構。

### B2 ✅ 不同子網路互通

> 你的答案：不行，缺路由

正確。兩台機器雖然在同一台 switch（L2）上，但屬於不同子網路，各自只會把封包直接送給同網段的對象，**跨網段要經過 router（L3 gateway）**。
- 和 K8s 的關係：跨 node 的 Pod 互通靠 CNI 處理，方式是加路由或 overlay（VXLAN 封裝），Phase 3 會實際看。

### B3 ⚠️ NAT / SNAT / DNAT

> 你的答案：NAT 是 network address transfer，轉址；不知道 SNAT DNAT

- 正確名稱：**Network Address Translation**。
- **SNAT（Source NAT）**：改寫封包的**來源**位址，在 routing **之後**做（POSTROUTING）。
  - 例子：家裡的路由器把內網 `192.168.x.x` 改寫成你的對外 IP 再送出去，這叫 **Masquerading**，是 SNAT 的一種特殊形式。
- **DNAT（Destination NAT）**：改寫封包的**目的**位址，在 routing **之前**做（PREROUTING）。
  - 例子：**port forwarding**（外部連路由器 8080 → 轉到內網某台的 80）、**load sharing**、transparent proxy。
- **和 K8s 的關係（很重要）**：你連到 Service 的 ClusterIP 時，kube-proxy（iptables 模式）就是用 **DNAT** 把目的位址改成某個後端 Pod 的 IP，而且不改寫 client IP。
  → K8s Service 本質上就是「DNAT + load sharing」。Phase 3 會用 `iptables-save` 實際看這些規則。

來源：
- Linux 2.4 NAT HOWTO — §3 The Two Types of NAT、§6 Saying How To Mangle The Packets，https://www.netfilter.org/documentation/HOWTO/NAT-HOWTO-3.html 、https://www.netfilter.org/documentation/HOWTO/NAT-HOWTO-6.html
- Kubernetes — Virtual IPs and Service Proxies > iptables proxy mode，https://kubernetes.io/docs/reference/networking/virtual-ips/

### B4 ⚠️ DNS 解析流程

> 你的答案：DNS 反著問每一層網域 . -> com -> .com.example -> .com.example.www；/etc/resolve.conf 設定 nameserver

「從右往左一層一層問」的概念正確。需要修正三點：
1. **網域寫法**：順序是 `.`（root）→ `com.` → `example.com.` → `www.example.com.`，不是 `.com.example`。
2. **逐層去問的是 recursive resolver，不是你的電腦**：
   1. 你的電腦把查詢送給 **recursive resolver**（ISP 或公司的 DNS，就是 resolv.conf 裡設定的那台）
   2. resolver 問 **root name server** → 得到 `.com` 的 TLD server
   3. resolver 問 **TLD server** → 得到 `example.com` 的 authoritative name server
   4. resolver 問 **authoritative server** → 得到 `www.example.com` 的 IP
   5. resolver 回傳給你，並依照 record 的 **TTL** 快取起來
3. **檔案名稱**是 `/etc/resolv.conf`（沒有 e）。另外，在問 DNS **之前**，Linux 會先依 `/etc/nsswitch.conf` 的 `hosts:` 這一行決定查詢順序。常見設定是 `hosts: files dns`，也就是先查 `/etc/hosts`，再查 DNS。
- 預告 Phase 3：resolv.conf 的 `search` 和 `ndots` 決定短名稱要怎麼補成完整名稱。名稱裡的點少於 `ndots` 個時，會依序接上 search 清單裡的網域去試。K8s Pod 裡 `curl my-svc` 能通，就是靠這個機制。

來源：
- AWS — What is DNS? > How Does DNS Route Traffic To Your Web Application?，https://aws.amazon.com/route53/what-is-dns/
- nsswitch.conf(5) — DESCRIPTION，https://man7.org/linux/man-pages/man5/nsswitch.conf.5.html
- resolv.conf(5) — nameserver / search / ndots，https://man7.org/linux/man-pages/man5/resolv.conf.5.html

### B5 ✅ L4 和 L7 LB

> 你的答案：L4 ip route LB，L7 可以做 path url route

結論正確。修正用詞：L4 是依 **IP + port（TCP/UDP）** 轉發，看不到 HTTP 內容；L7 能解析 HTTP，可以依 path、host、header 分流。
- 和 K8s 的關係：**Service 是 L4**；**Ingress / Gateway API 是 L7**，`/api` 和 `/web` 分流就是寫在 Ingress 裡。

### B6 ⚠️ `certificate verify failed`

> 你的答案：沒有對應根憑證在主機 CA Store、加密庫版本不相容

- 第一個 ✅：伺服器用的是自簽或私有 CA 簽的憑證，本機的 CA store 不信任它。
- 第二個 ⚠️：版本不相容通常是 **handshake 失敗**，不是 verify failed。verify failed 其他常見的原因：
  - 憑證**過期**
  - **hostname 不符**：連線用的名稱不在憑證的 SAN 裡
  - 本機**系統時間錯誤**
  - 伺服器沒給完整的**憑證鏈**（缺中繼憑證）
- 和 K8s 的關係：K8s 叢集有自己的 CA，所以 kubeconfig 裡帶著 `certificate-authority-data`，kubectl 才能驗證 apiserver。kubeadm 憑證過期是很常見的叢集故障，Phase 5 會練。

---

## C. Container

### C1 ❌ Container 和 VM 的差異

> 你的答案：不知道

| | VM | Container |
|---|---|---|
| 虛擬化的對象 | 硬體（由 hypervisor 模擬） | 作業系統層級：只是 host 上的**程序** |
| Kernel | 每台 VM 有**自己的 kernel** | **共用 host 的 kernel** |
| 啟動速度 | 開機要分鐘級 | 起一個程序，秒級 |
| 隔離強度 | 強 | 相對弱（共用 kernel） |

**Container ＝ 一般 Linux 程序 ＋ namespace（隔離：看得到什麼）＋ cgroup（限制：能用多少）**

- **namespace**：把一種全域系統資源包成一個抽象層，讓裡面的程序以為自己擁有獨立的一份。種類：

  | Namespace | 隔離什麼 |
  |---|---|
  | PID | 程序 ID（container 裡自己是 PID 1） |
  | Network | 網路裝置、網路堆疊、port |
  | Mount | 掛載點（自己的檔案系統視圖） |
  | UTS | hostname |
  | IPC | System V IPC、POSIX message queue |
  | User | user / group ID |
  | Cgroup | cgroup 根目錄 |
  | Time | boot / monotonic clock |

- **cgroup**：kernel 功能，把程序分組成階層，並**限制和監控**它們的資源用量（CPU、記憶體等）。
- 和 K8s 的關係：**同一個 Pod 裡的多個 container 共用 network namespace**，所以彼此可以用 `localhost` 互連。Pod 的 `resources.limits` 最後會被寫成 cgroup 設定。
- **Day 2 會在 VM 裡用 `unshare` 和 cgroup 親手做一個「陽春 container」。**

來源：
- namespaces(7) — DESCRIPTION、Namespace types 表，https://man7.org/linux/man-pages/man7/namespaces.7.html
- cgroups(7) — DESCRIPTION、Terminology，https://man7.org/linux/man-pages/man7/cgroups.7.html

### C2 ⚠️ Multi-stage Dockerfile

> 你的答案：
> ```
> from node-22 as builder
> npm build
> ...
> from nginx as deploy
> copy dist /html/nginx/default/
> expose 80
> entrypoint nginx -d
> ```
> build 與 deploy stage 使用不同的 base image。

架構方向對（build stage 用 node，runtime stage 用 nginx）。主要錯誤：

1. **少了 multi-stage 最關鍵的 `COPY --from=builder`**。沒有它，第二個 stage 拿不到第一個 stage 的產物；而 `dist` 正是在 builder 裡 build 出來的。
2. 沒有 `WORKDIR`、沒有複製原始碼、沒有安裝依賴；`npm build` 應該是 `npm run build`。
3. Image 名稱是 `node:22`（`name:tag`），不是 `node-22`。
4. nginx 官方 image 放靜態檔的路徑是 `/usr/share/nginx/html`。
5. `nginx -d` 不存在。**更重要的觀念：container 的主程序必須在前景執行**，否則 PID 1 一結束，container 就停了；在 K8s 上會變成一直重啟（CrashLoopBackOff）。nginx 官方 image 的預設 CMD 已經是前景執行，不用自己寫。

訂正版：
```dockerfile
# ---- build stage ----
FROM node:22 AS builder
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build

# ---- runtime stage ----
FROM nginx:alpine
COPY --from=builder /app/dist /usr/share/nginx/html
EXPOSE 80
# 不寫 CMD：沿用 nginx 官方 image 的預設（前景執行）
```

**為什麼要用 multi-stage**：「使用不同 base image」是**做法**，不是**目的**。目的是讓最終 image 只放執行需要的產物，**不帶 build 工具和中間檔**，所以 image 更小，攻擊面也更小。

來源：Docker Docs — Multi-stage builds（`COPY --from=<stage>`；"a tiny production image with nothing but the binary inside"），https://docs.docker.com/build/building/multi-stage/

### C3 ⚠️ OOMKilled 是誰殺的

> 你的答案：docker engine，deploy limit

- 「依據是 memory limit」✅
- 「docker engine 殺的」❌：殺掉 container 的是 **Linux kernel 的 OOM killer**。Docker 或 K8s 只是把 limit 寫進 cgroup；程序用量超過 cgroup 的記憶體上限時，kernel 的 out-of-memory 子系統會終止 container 裡的程序。
- K8s 會把終止原因顯示成 `OOMKilled`，**exit code 137**。
  - 137 = 128 + 9，也就是被 **signal 9（SIGKILL）** 殺掉，可以接回 A2。看到 exit code 137，就先想到 OOM。
- 如果是可以重啟的 container，K8s 會自動把它重啟。

來源：Kubernetes — Resource Management for Pods and Containers，https://kubernetes.io/docs/concepts/configuration/manage-resources-containers/

### C4 ✅ 先 COPY package.json 再 npm install

> 你的答案：有效利用 docker layer cache

正確。補上機制：**某一層一旦改變，它和之後的所有層都要重新 build**。依賴（package.json）很少變，原始碼常常變。先裝依賴，改程式碼時只會讓 `COPY . .` 之後的層失效，`npm install` 那層可以沿用快取。

來源：Docker Docs — Build cache > How the build cache works，https://docs.docker.com/build/cache/

---

## D. 虛擬化 / Multipass

### D1 ⚠️ VM 網路模式

> 你的答案：區網其他電腦連到 VM：bridge；host 和 VM 之間能互通：host-only；兩台 NAT VM：轉址，通常不在同個 LAN 上，且沒有路由表

前兩個 ✅。第三個方向對，原因要講得更精確。VirtualBox 的 NAT 模式是**每張 NAT 網卡各自有一台私有的虛擬路由器**，VM 躲在後面，外面連不進來，而且官方文件明寫「預設 VM 之間無法互相溝通」。每台 VM 都拿到 `10.0.2.x` 這段的 IP（通常都是 `10.0.2.15`），彼此沒有連在一起。

| 模式 | VM↔Host | VM↔VM | VM→外網 | 外網→VM |
|---|---|---|---|---|
| NAT | 經 port forward | ❌ | ✅ | 經 port forward |
| NAT Network | 經 port forward | ✅ | ✅ | 經 port forward |
| Bridged | ✅ | ✅ | ✅ | ✅（直接在實體 LAN 上） |
| Host-only | ✅ | ✅ | ❌ | ❌ |

→ **這就是路線圖第 3 節說的 Multipass + VirtualBox 網路坑**：預設只有 NAT 網卡，所以 3 台 VM 組不成 K8s 叢集，必須加一張 bridged 或 host-only 網卡。

來源：VirtualBox Manual Ch.6 — §6.3 NAT、§6.4 NAT Network、§6.5 Bridged、§6.7 Host-only、Table 6.1，https://www.virtualbox.org/manual/ch06.html

### D2 ❌ cloud-init

> 你的答案：不知道

- **cloud-init 是業界標準、跨發行版的雲端 instance 初始化工具。** VM **第一次開機**時，它會依照你給的設定（user-data）自動設定網路、儲存、SSH key、安裝套件、寫檔案、執行指令。
- 用途：讓「建一台 VM 並設定好」變成**可重複、可版控**的一份 YAML，取代每次手動 ssh 進去敲指令。
- Multipass 直接支援：
  ```yaml
  # node.yaml
  #cloud-config
  package_update: true
  packages:
    - curl
  runcmd:
    - swapoff -a
    - sed -i '/^[^#].*\sswap\s/ s/^/#/' /etc/fstab
  ```
  ```bash
  multipass launch --name w1 --cloud-init node.yaml
  ```
- Phase 1 第 3 次建叢集時，會把所有 node 前置作業都寫成 cloud-init。

來源：cloud-init documentation，https://docs.cloud-init.io/en/latest/

---

## E. 工具

### E1 ✅ YAML 判讀

> 你的答案：有錯，縮排，2 個 sidecar, web（附訂正版）

正確，訂正版也對。精確描述原本的錯誤：`image: busybox` 縮排到最左邊，變成跟 `containers` 同一層的 key，所以：
- `containers` 裡還是 2 個 container（web、sidecar）
- 但 **sidecar 沒有 image**，送進 K8s 會驗證失敗
- 多出一個不屬於任何 container 的頂層 `image` 欄位

補充：list 項目寫成 `ports:\n- containerPort` 或 `ports:\n  - containerPort`，兩種縮排都合法，只要同一份文件保持一致。

### E2 ❌ Bash 迴圈

> 你的答案：不會

```bash
for n in cp1 w1 w2; do
  multipass exec "$n" -- uptime
done
```
- `for 變數 in 清單; do ...; done` 是 Bash 最常用的迴圈。
- `"$n"`：取變數值，加引號是好習慣，避免值裡有空白時被拆開。
- `--`：分隔線，表示後面是要在 VM 裡執行的指令，不是 multipass 自己的參數。
- 你的 Windows 上，**PowerShell 版**：
  ```powershell
  foreach ($n in 'cp1','w1','w2') { multipass exec $n -- uptime }
  ```
- Day 3 會補 Bash 基礎（變數、迴圈、條件判斷、寫成 script），之後自動化建叢集一定會用到。

---

## F. 分散式系統概念

### F1 ✅ Desired state + reconciliation loop

> 你的答案：desired state 是想要的狀態，reconciliation loop 是調和的過程，恢復到想要的狀態；刪掉 1 個 Pod，會自行找到 node 部署 1 個 pod 將狀態恢復到 3 個

正確。精確化三點：
1. **controller 是一個永不結束的 control loop**：持續 watch 叢集的**目前狀態**，跟你宣告的**期望狀態**比對，有差距就修正。
2. 實際負責的是 **ReplicaSet controller**（Deployment 管理 ReplicaSet，ReplicaSet 管理 Pod）。它發現「目前 2 個、期望 3 個」，就**建立一個新的 Pod**。
3. 新 Pod 是**全新的**，名字和 IP 都不同，不是把刪掉的那個「恢復」回來。選 node 的是 **scheduler**，在 node 上把 container 跑起來的是 **kubelet**。
   → 這就是為什麼不能把 Pod IP 寫死，要透過 Service 連線。

來源：Kubernetes — Controllers，https://kubernetes.io/docs/concepts/architecture/controller/

### F2 ⚠️ etcd 奇數台

> 你的答案：因為要決定誰是 master；3 台能壞 1 台 ✅；4 台能壞 2 台 ❌

- **Quorum（多數）公式**：`quorum = floor(n/2) + 1`；**可容忍故障數 = n − quorum**

  | 台數 | Quorum | 可壞幾台 |
  |---|---|---|
  | 1 | 1 | 0 |
  | 2 | 2 | 0 |
  | 3 | 2 | **1** |
  | 4 | 3 | **1**（不是 2） |
  | 5 | 3 | 2 |

- **為什麼是奇數**：從奇數台再加 1 台，quorum 會變大，但可容忍的故障數不變（3→4 都只能壞 1 台），等於多花一台機器卻沒有多一點容錯，還多一個可能壞掉的節點。
- 「要決定誰是 master」只對一半：Raft 選 leader 和每次寫入都需要**過半數**同意，但偶數台也選得出 leader。奇數的理由是**容錯成本效益**。另外，4 台如果因網路分割成 2+2，兩邊都不過半，**整個叢集無法寫入**。
- 和 K8s 的關係：etcd 存放整個叢集的狀態。HA control plane 通常用 3 或 5 台，原因就在這張表。
- **作答提醒**：這題先寫公式再代數字，就不會線性外推出「4 台壞 2 台」。

來源：etcd v3.5 FAQ — Why an odd number of cluster members?，https://etcd.io/docs/v3.5/faq/

---

## 結論：Phase 0 調整

網路基礎比預期好，Phase 0 從原本的 2 週**縮短為約 6 天**，集中補缺口：

| Day | 主題 | 對應題目 |
|---|---|---|
| Day 2 | **Container 底層原理**（最優先）：建一台 Ubuntu VM，用 `unshare` 體驗 namespace、用 cgroup 限制記憶體並故意觸發 OOM、看 exit code 137 | C1、C3、A2 |
| Day 3 | **Node 維運用的 Linux + Bash**：systemd/journalctl、swap/fstab、df/du、Bash 變數/迴圈/條件/script | A1、A3、A4、E2 |
| Day 4 | **NAT 與 DNS 實作**：用 iptables 做 SNAT/DNAT、用 `dig +trace` 看完整解析鏈 | B3、B4 |
| Day 5 | **Multipass 環境準備**：升級 Multipass、清出磁碟空間、cloud-init、加第二張網卡並驗證 VM 互通 | D1、D2 |
| Day 6 | **Dockerfile 實作 + 複測**：把自己的 app 寫成 multi-stage image；重測今天的 ⚠️/❌ 題 | C2 + 全部 ⚠️/❌ |

F2（quorum）已經在本文件訂正，Phase 5 做 etcd 備份時會再驗收。

**Day 2 開始前的準備**：Day 2 需要一台 Ubuntu 24.04 VM。C 槽目前只剩約 30 GB，建一台 VM 還夠，但 Day 5 建 3 台前一定要先清空間。
