# Day 5 — Multipass 環境：固定 IP 與 cloud-init

日期：2026-12-28
路線圖：[[00-k8s-roadmap]] ｜ 對應錯題：D2、E2（[[2026-12-21-day1-phase0-correction]]）、VM 換 IP（[[2026-12-21-multipass-hcs-driver]]） ｜ 訂正：[[2026-12-29-day5-correction]]

**今天的目標**：執行一支 script，就得到 Phase 1 要用的三台 node：`cp1`、`w1`、`w2`。IP 固定、名稱互通、前置作業都做好。

**做法**：先把預測填在 `＿＿`，再執行、對照。教材的做法都已在本機實測 [1]。

⚠️ **在哪裡執行**：`multipass` 指令在 **Windows 的 Git Bash**（VS Code 終端機可以選）執行，不是在 `lab` 裡。每次開新的終端機，先執行：
```bash
export MSYS_NO_PATHCONV=1                  # 不讓 Git Bash 改寫 /home/... 這種路徑
mkdir -p /c/Users/user/mvp/k8s/cluster && cd /c/Users/user/mvp/k8s/cluster
```

---

## 觀念 1：為什麼一定要固定 IP

VM 的 IP 由 DHCP 分配，重開機就會變。但 kubeadm 會把 control plane 的 IP 寫進**憑證**，官方說明：改了 IP 就要重新簽發憑證，並重啟相關元件 [2]。

三種做法的實測結果 [1]：

| 做法 | 固定 IP | Multipass 還管得到嗎 |
|---|---|---|
| A. 關掉 DHCP，只用靜態 IP | ✅ | ❌ `list` 的 IP 是 `--`，`exec` 出現 `IP not available`，`launch` 等到逾時 |
| B. 保留 DHCP，加一個固定 IP，並在初始化時執行 `netplan apply` | ✅ | ❌ DHCP 位址跟著換掉，Multipass 仍連舊的，`exec` 逾時 |
| **C. 保留 DHCP，加一個固定 IP；設定檔留給下次開機用，現在只用 `ip addr add` 補上** | ✅ | ✅ |

Multipass 是用 DHCP 拿到的位址連進 VM，所以那個位址要留著。官方的固定 IP 教學也是「**保留 DHCP，多加一個固定 IP**」[3]。官方是另外接一張網卡，我們直接加在 `eth0` 上，比較簡單。

> [!warning] 已知風險
> 固定 IP 和 DHCP 在同一個網段（`10.97.0.0/24`），DHCP **有可能**把 `.11`、`.21`、`.22` 發給別台 VM。Windows 的 DHCP 會不會自動避開，還沒查證。如果某台 node 突然連不上，先用 `multipass list` 看有沒有重複的 IP。

## 觀念 2：cloud-init

VM **第一次開機**時，照一份 YAML 自動設定好機器。今天用到兩個模組，都是**每台 VM 只執行一次**（once-per-instance）[4]：

| 模組 | 用途 |
|---|---|
| `write_files` | 寫入檔案 |
| `runcmd` | 執行指令，在開機的最後階段執行 |

重點：`runcmd` 重開機後**不會**再跑一次。所以每項設定都要想兩件事（Day 3 的「現況和設定」）：

| | 現在生效 | 重開機後還在 |
|---|---|---|
| 固定 IP | `ip addr add` | `/etc/netplan/60-static.yaml` |
| `ip_forward` | `sysctl --system` | `/etc/sysctl.d/k8s.conf` |
| swap | `swapoff -a` | 註解掉 `/etc/fstab` |

---

## 實驗 1：先抓錯，再開機

開一台 VM 要好幾分鐘，YAML 寫錯就白等了，所以先驗證。這份檔案有 **3 個錯**：
```bash
cat > broken.yaml <<'EOT'
#cloud-config 
package_update: true
packages:
  - curl
runcmd:
  - "echo status: ready"
EOT
multipass transfer broken.yaml lab:/home/ubuntu/
multipass exec lab -- sudo cloud-init schema -c /home/ubuntu/broken.yaml
```
**預測**（先用眼睛找）：
1. 三個錯分別是什麼？ 第一行期待 #cloud-config , package is unexpected attribute, runcmd expects string of array.

修改 `broken.yaml`，重新 `transfer` 和驗證，直到出現 `Valid schema`。

> [!success]- 實測結果
> 1. 第一行必須是 `#cloud-config`。少了它，cloud-init 認不出這是什麼檔案：`Unrecognized user-data header`
> 2. `package` 應該是 `packages`：`Additional properties are not allowed ('package' was unexpected)`
> 3. `echo status: ready` 裡的「冒號加空格」被 YAML 當成 map：`{'echo status': 'ready'} is not of type 'string'`。整行要加引號：`- 'echo status: ready'`
>
> 第 1 個錯修好後，才會看到後面兩個。

---

## 實驗 2：寫 node 的模板

三台 node 只有 IP 不同，所以用一份模板，IP 的位置先寫 `__IP__`：
```bash
cat > node.tmpl.yaml <<'EOT'
#cloud-config
write_files:
  - path: /etc/netplan/60-static.yaml
    permissions: '0600'
    content: |
      network:
        version: 2
        ethernets:
          eth0:
            addresses: [__IP__/24]
  - path: /etc/cloud/templates/hosts.debian.tmpl
    append: true
    content: |
      10.97.0.11 cp1
      10.97.0.21 w1
      10.97.0.22 w2
  - path: /etc/sysctl.d/k8s.conf
    content: |
      net.ipv4.ip_forward = 1
runcmd:
  - ip addr add __IP__/24 dev eth0
  - sysctl --system
  - swapoff -a
  - sed -i '/^[^#].*\sswap\s/ s/^/#/' /etc/fstab
  - date >> /root/runcmd.log
EOT
```
- `60-static.yaml` **沒有寫 `dhcp4`**：netplan 會依檔名順序合併，後面的檔案只補上新的 key 或覆蓋相同的 key [5]。`50-cloud-init.yaml` 裡的 `dhcp4: true` 因此會保留。
- **不直接改 `/etc/hosts`**：Multipass 的 VM 開啟了 `manage_etc_hosts`，這個檔案由 cloud-init 用模板產生 [4]，直接改的內容重開機後可能消失。所以改的是**模板**。
- `append: true` 很重要：沒寫的話，`write_files` 會**覆蓋**整個檔案 [4]。
- 最後一行 `date` 是用來證明 `runcmd` 執行過幾次。

---

## 實驗 3：自己寫 `mk-nodes.sh`

把下面的骨架存成 `mk-nodes.sh`，完成 4 個 `TODO`：
```bash
#!/usr/bin/env bash
set -eu
# TODO 1：for 迴圈，entry 依序是 cp1:10.97.0.11、w1:10.97.0.21、w2:10.97.0.22
entries="cp1:10.97.0.11 w1:10.97.0.21 w2:10.97.0.22"
for entry in $entries;
do
  name="${entry%%:*}"      # 冒號前面，例如 cp1
  ip="${entry#*:}"         # 冒號後面，例如 10.97.0.11

  # TODO 2：用 sed 把 node.tmpl.yaml 的 __IP__ 換成 $ip，輸出到 "$name.yaml"
  #         想一想：sed 要用單引號還是雙引號？（Day 3 Q6）
  sed "s/__IP__/$ip/g" node.tmpl.yaml > "$name.yaml"
  # TODO 3：如果這台 VM 已經存在，就印訊息並跳過（continue）
  #         提示：multipass info "$name" 的 exit code，存在時是 0
  if multipass info "$name" > /dev/null 2>&1; then
     echo "$name already exists, skip"
     continue
  fi
  # TODO 4：multipass launch 24.04，--cpus 2 --memory 2G --disk 10G，加上 --name 和 --cloud-init
  multipass launch 24.04 --cpus 2 --memory 2G --disk 10G --name "$name" --cloud-init "$name.yaml"
done
# 迴圈結束
multipass list
```
**先檢查，再執行**：
```bash
bash -n mk-nodes.sh && echo "syntax ok"     # 只檢查語法，不執行
time bash mk-nodes.sh     吃                  # 實測每台約 2.5 分鐘；期間其他 multipass 指令可能沒回應
```

> [!warning] 如果 `launch` 逾時
> VM 可能還在背景啟動 [6]。先用 `multipass list` 看狀態，不要馬上刪掉。

> [!success]- 參考解答（做完再看）
> ```bash
> #!/usr/bin/env bash
> set -eu
> for entry in cp1:10.97.0.11 w1:10.97.0.21 w2:10.97.0.22; do
>   name="${entry%%:*}"
>   ip="${entry#*:}"
>   sed "s/__IP__/$ip/" node.tmpl.yaml > "$name.yaml"
>   if multipass info "$name" >/dev/null 2>&1; then
>     echo "$name already exists, skip"
>     continue
>   fi
>   multipass launch 24.04 --name "$name" --cpus 2 --memory 2G --disk 10G --cloud-init "$name.yaml"
> done
> multipass list
> ```
> `sed` 要用**雙引號**，`$ip` 才會被代入。

驗收，用你 Day 3 寫的 `node-check.sh` 檢查每一台：
```bash
multipass exec lab -- cat /home/ubuntu/node-check.sh > node-check.sh
for n in cp1 w1 w2; do
  multipass transfer node-check.sh "$n:/home/ubuntu/"
  multipass exec "$n" -- bash node-check.sh || echo "$n NOT READY"
done
multipass exec cp1 -- ping -c1 w1
```
> 刪掉 VM 再用同一個 IP 重建後，Windows 可能暫時 ping 不到它：Windows 還記著舊 VM 的 MAC。稍等再試，或先從另一台 VM ping。

**預測**：
1. `ip_forward` 這次是 PASS 還是 FAIL？為什麼？ PASS, cloud-init 已經將 ip_forward 設定為 1。

> [!success]- 實測結果
> 全部 PASS，`failed: 0`。`ip_forward` 由 `/etc/sysctl.d/k8s.conf` 加上 `sysctl --system` 打開了。`ping w1` 會通，因為 `/etc/hosts` 有名稱。

---

## 實驗 4：重開機

這是今天最重要的驗證。
```bash
multipass list                                             # 記下 w1 的兩個 IP
multipass restart w1
sleep 60                                                   # 等它開完機
multipass list
multipass exec w1 -- ip -br -4 addr show eth0
multipass exec w1 -- tail -3 /etc/hosts
multipass exec w1 -- sysctl net.ipv4.ip_forward
multipass exec w1 -- sudo cat /root/runcmd.log
```
**預測**：
1. 兩個 IP 中，哪個會變、哪個不變？ 10.97.0.21 不變，DHCP會變
2. `runcmd.log` 會有幾行？ 1
3. `runcmd` 沒有再跑，固定 IP 為什麼還在？ 60-static.yaml 

> [!success]- 實測結果
> 1. DHCP 的會變（實測 `.28` → `.163`），`.21` 不變
> 2. **1 行**：`runcmd` 每台 VM 只執行一次
> 3. 開機時 netplan 讀了 `60-static.yaml`。`ip addr add` 只負責第一次開機
>
> - `multipass list` **不一定會列出固定 IP**，要以 VM 裡的 `ip addr` 為準。
> - 剛重開時，`exec` 會出現 `IP not available`。實測約 45 秒後恢復，稍等再試；一直沒恢復，才是觀念 1 的問題。

再看一件和 Phase 1 有關的事：
```bash
multipass exec w1 -- ip route get 1.1.1.1
```
**預測**：
4. `src` 會是哪個 IP？ 10.97.0.21

> [!success]- 實測結果
> 是 **DHCP 的 IP**，不是 `.21`，因為預設路由是 DHCP 給的。
>
> kubeadm 沒有指定時，會使用**有預設 gateway 的網卡**上的 IP [2]；kubelet 會使用 node 的**預設 IPv4 位址** [7]。這張網卡上有兩個 IP，讓它們自己選，就可能選到會變的那個。所以 Phase 1 要明確指定：
> - `kubeadm init --apiserver-advertise-address=10.97.0.11`
> - 每台 node 的 kubelet 加上 `--node-ip=<固定 IP>`

做完後**保留這三台**給 Phase 1，先關機省記憶體：
```bash
multipass stop cp1 w1 w2
```

---

## 重點整理

1. K8s 的憑證綁定 IP，所以 node 的 IP 必須固定。
2. Multipass 要靠 DHCP 位址管理 VM：**保留 DHCP，再多加一個固定 IP**。
3. cloud-init 第一行必須是 `#cloud-config`；開機前先用 `cloud-init schema -c` 驗證。
4. `write_files` 和 `runcmd` 每台 VM 只執行一次，所以要同時處理「現在」和「重開機後」。
5. 一台機器有兩個 IP 時，不要讓 kubeadm 和 kubelet 自己選。

---

## 驗收題（不看上面；每一小題都要回答，寫指令的題目先執行過再交）

1. 你的 kubeadm 叢集原本正常，重開機後 worker 全部連不到 control plane。
   (a) 最可能的原因是什麼？固定ip 還沒起來，導致暫時連線不到cp。
   (b) 為什麼把 kubeconfig 裡的 IP 改成新的還不夠？憑證還要重簽。

2. 同事把 VM 的 netplan 改成 `dhcp4: false` 加上靜態 IP。之後 VM ping 得到，但 `multipass exec` 不能用。
   (a) 為什麼？
   (b) 應該怎麼設定？需要dhcp4:true 配一個靜態ip

3. 你在 cloud-init 只寫了 `runcmd: [swapoff -a, sysctl -w net.ipv4.ip_forward=1]`。
   (a) 第一次開機後，兩項設定有沒有生效？有
   (b) 假設 image 的 `/etc/fstab` 裡有 swap，重開機後這兩項各會怎樣？為什麼？掛載swap，ip_forward=0, 因為沒有寫入/etc/systcl.conf
   (c) 各要補什麼，重開機後才會保持正確？移除/etc/fstab swap那一行，寫入 /etc/sysctl.conf

5. 你想在所有 node 的 `/etc/hosts` 加一筆 `10.97.0.50 registry`。
   (a) 為什麼不直接改 `/etc/hosts`？
   (b) 寫出 `write_files` 的片段。漏掉哪個欄位會造成嚴重問題？append: true ，會直接複寫原本的設定

6. 找出錯誤並改正：
   ```yaml
   # cloud-config
   packages: <-- unexpected attribute
     - containerd
   runcmd:
     - 'echo note: done > /root/done' <--- wrap with single quote
   ```

7. node 有 `10.97.0.98`（DHCP）和 `10.97.0.11`（固定）兩個 IP。
   (a) 不指定時，kubeadm 和 kubelet 怎麼選 IP？有什麼風險？選擇 DHCP 連線不到control panel
   (b) 各用哪個參數指定？kubeadm: --apiserver-advertise-address , kubelet: --node-ip

8. 貼上你的 `mk-nodes.sh`。
   (a) 連續執行兩次，第二次會發生什麼？skip , because the instances have been up.
   (b) 為什麼這個特性很重要？避免ip 衝突。

---

## References

1. 本機實測 2026-12-28：Windows 10 Home、Multipass 1.17.2（HCS driver）、Ubuntu 24.04、cloud-init 26.2。用臨時 VM 比較三種固定 IP 的做法，並測試重開機、`cloud-init schema` 和參考解答。做法 B 的原因來自 Multipass daemon log：`Multiple permanent IPv4 neighbors for 52-54-00-ec-6f-52, using 10.97.0.118`
2. Kubernetes — Creating a cluster with kubeadm > Network setup（"tries to find a usable IP on the network interfaces associated with a default gateway"；"Changing these IP addresses would require signing new certificates and restarting the affected components"），https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/create-cluster-kubeadm/
3. Multipass — Configure static IPs（"instances get an extra IP that does not change with restarts"；"Instances retain the usual default interface with a DHCP-allocated IP"），https://canonical.com/multipass/docs/latest/how-to-guides/manage-instances/configure-static-ips/
4. cloud-init — Module reference（`write_files`、`runcmd`："Module frequency: once-per-instance"；`write_files`："Existing files will be overridden"；`manage_etc_hosts`），https://docs.cloud-init.io/en/latest/reference/modules.html
5. Netplan — General structure（"Lexicographically later files … amend (new mapping keys) or override (same mapping keys) previous ones"），https://netplan.readthedocs.io/en/stable/structure-id/
6. Multipass — launch > Timeout（"The instance may continue starting in the background"），https://canonical.com/multipass/docs/latest/reference/command-line-interface/launch/
7. Kubernetes — kubelet `--node-ip`（"If unset, kubelet will use the node's default IPv4 address"），https://kubernetes.io/docs/reference/command-line-tools-reference/kubelet/
8. cloud-init — CLI > schema，https://docs.cloud-init.io/en/latest/reference/cli.html
