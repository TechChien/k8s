# Day 5 — 固定 IP 與 cloud-init：驗收題訂正

日期：2026-12-29
題目與教材：[[2026-12-28-day5-multipass-cloud-init]] ｜ 路線圖：[[00-k8s-roadmap]]

判定標記：✅ 正確　⚠️ 方向對，但不完整或有錯　❌ 錯誤或未作答
題號依教材原本的 1～7（檔案裡的編號後來變成跳過 4）。

---

## 總覽：15 小題，8✅ 4⚠️ 3❌（預測 6 題對 5 題）

| 題 | (a) | (b) | (c) | 差在哪裡 |
|---|---|---|---|---|
| 1. 重開機後連不到 | ❌ | ✅ | — | 原因是 **IP 換了**，不是「還沒起來」 |
| 2. 關掉 DHCP | ❌ 未作答 | ✅ | — | |
| 3. 只寫 `runcmd` | ✅ | ✅ | ✅ | |
| 4. 加一筆 hosts | ❌ 未作答 | ⚠️ | — | 沒寫出片段 |
| 5. 改 YAML | ⚠️ | — | — | 漏掉第一行的錯 |
| 6. 兩個 IP | ⚠️ | ✅ | — | 風險沒說清楚 |
| 7. `mk-nodes.sh` | script ✅、(a) ✅ | ⚠️ | — | 重要性不是「避免 IP 衝突」 |

### 觀察到的模式

1. **Bash 迴圈補起來了**：Day 1 E2 寫「不會」，這次 4 個 TODO 全對，雙引號、`continue`、exit code 都用對。
2. **「現況和設定」真的懂了**：Q3 三小題全對。這是 Day 2、Day 3 一直出現的弱點。
3. **兩題的「為什麼」沒有作答**：Q2(a)、Q4(a) 都只答了怎麼做。交卷前先數一下有幾小題。

### ✅ 實作已完成（2026-12-29 晚上，agent 在 VM 內確認）

訂正當下還找不到三台 node，之後使用者用自己的 `mk-nodes.sh` 建好了：
- `cp1`、`w1`、`w2` 的固定 IP、`/etc/hosts`、`ip_forward` 都正確，`node-check.sh` 都是 `failed: 0`
- `w1` 重開後：`journalctl --list-boots` 有 2 筆，DHCP 由 `.14` 換成 `.245`，`10.97.0.21` 不變，`ip_forward = 1`，`runcmd.log` 仍是 1 行
- **教訓**：第一次回報「重開後 IP 還在」時，`w1` 其實沒有重開（開機紀錄只有 1 筆）。要先用 `uptime -s` 或 `journalctl --list-boots` 證明重開機發生了

---

## 預測

只錯一題：`ip route get 1.1.1.1` 的 `src` 是 **DHCP 的 IP**，不是 `10.97.0.21`。預設路由是 DHCP 給的，並且帶著 `src <DHCP IP>`。這一題就是 Q6 的根據。

---

## Q1 重開機後 worker 連不到 control plane

**(a) ❌**
> 你的答案：固定ip 還沒起來，導致暫時連線不到cp。

最可能的原因是**沒有設定固定 IP，重開機後 DHCP 給了新的 IP**。worker 的設定裡還是舊的 IP，所以連不到。

「暫時」表示等一下就會好，但這個問題**等再久都不會好**。(b) 問「把 IP 改成新的」，也表示 IP 已經換了。
排錯時的分辨方法：等一分鐘再試。會恢復的是還在開機；不會恢復的，就比對 `ip addr` 和設定裡的 IP。

**(b) ✅** 憑證要重簽。補充：IP 寫在憑證的 SAN 裡，重簽後還要重啟相關元件 [2]。

## Q2 關掉 DHCP 之後 `multipass exec` 不能用

**(a) ❌ 未作答**

Multipass 用 **DHCP 拿到的位址**連進 VM。關掉 DHCP 後它不知道要連哪裡，所以 `list` 顯示 `--`，`exec` 出現 `IP not available`。VM 的網路其實是好的，所以 ping 得到。

**(b) ✅** `dhcp4: true`，再多加一個靜態 IP。

## Q3 只寫 `runcmd` 全對

(b) 路徑打錯了：`/etc/systcl.conf` → `/etc/sysctl.conf`。(c) 有寫對。

(c) 寫 `/etc/sysctl.conf` 在 Ubuntu 24.04 有效，因為 `/etc/sysctl.d/99-sysctl.conf` 是指向它的 symlink [1]。建議改用 **`/etc/sysctl.d/k8s.conf`**：這是 Kubernetes 官方文件的做法 [3]，自己的設定獨立一個檔案，不會和系統的混在一起。

## Q4 在所有 node 加一筆 hosts

**(a) ❌ 未作答**

Multipass 的 VM 開啟了 `manage_etc_hosts`，`/etc/hosts` 由 cloud-init 用**模板**產生 [4]。直接改的內容，重開機後可能被蓋掉。所以要改模板。

**(b) ⚠️** `append: true` 和後果都對，但題目要求寫出片段：
```yaml
write_files:
  - path: /etc/cloud/templates/hosts.debian.tmpl
    append: true
    content: |
      10.97.0.50 registry
```

## Q5 改 YAML ⚠️

`packages` 和加引號都改對了，但漏掉第一行：
```yaml
# cloud-config      ← 多了一個空格，還是錯的
```
實測你的版本 [1]：`Unrecognized user-data header in g5b.yaml: "# cloud-config"`。刪掉空格後才是 `Valid schema`。

`#cloud-config` 看起來像註解，其實是**檔案類型的標記**，要一字不差。這也是最值得養成習慣的一點：**執行一次 `cloud-init schema -c` 就會發現**。

## Q6 一台 node 有兩個 IP

**(a) ⚠️**
> 你的答案：選擇 DHCP 連線不到control panel

- 怎麼選：kubeadm 找**有預設 gateway 的網卡**上的 IP [2]；kubelet 用 node 的**預設 IPv4 位址** [5]。在這裡很可能選到 DHCP 的那個。
- 風險要講清楚時間點：**建立當下一切正常，重開機後 IP 換了才壞掉**。因為當下看不出來，所以更危險。
- 名詞：control **plane**，不是 panel。

**(b) ✅** `--apiserver-advertise-address`、`--node-ip`

## Q7 `mk-nodes.sh`

**script ✅** 用假的 `multipass` 指令測試 [1]：第一次依序建立三台，參數正確，三份 YAML 的 IP 也都正確；第二次三台都 `skip`，`exit=0`。

**(a) ✅** 跳過已經存在的。

**(b) ⚠️**
> 你的答案：避免ip 衝突

不會有 IP 衝突，因為 Multipass 不允許同名的 VM。實測：`launch failed: instance "lab" already exists` [1]。

真正的原因是 **script 可以放心重跑**。例如 `w1` 建立時逾時，script 會因為 `set -e` 停下來。修好後重跑：
- 有檢查：`cp1` 跳過，從還沒建立的繼續。
- 沒檢查：第一台 `cp1` 就因為「已經存在」失敗，永遠走不到後面。

這個特性叫 **idempotent（冪等）**：執行一次和執行很多次，結果都一樣。K8s 的 `kubectl apply` 也是同樣的觀念。

---

## 要你動手的部分：建立三台 node（✅ 已完成）

在 Windows 的 **Git Bash**：
```bash
export MSYS_NO_PATHCONV=1
mkdir -p /c/Users/user/mvp/k8s/cluster && cd /c/Users/user/mvp/k8s/cluster
# 1. 執行教材實驗 2 的指令，產生 node.tmpl.yaml
# 2. 把你寫的 script 存成 mk-nodes.sh
bash -n mk-nodes.sh && bash mk-nodes.sh        # 約 7 分鐘
# 3. 執行教材實驗 3 的驗收：三台都要是 failed: 0
# 4. 做完實驗 4 的重開機驗證
```

---

## 一定要記住的四句話

1. **重開機後等不好的連線問題，先懷疑 IP 換了。**
2. **Multipass 靠 DHCP 位址管理 VM**：不要關 DHCP，多加一個固定 IP。
3. **`#cloud-config` 不是註解**，中間不能有空格；開機前先跑 `cloud-init schema -c`。
4. **script 要能安全重跑（idempotent）**：先檢查存不存在，再建立。

Q1(a)、Q2(a)、Q4(a)、Q5、Q7(b) 會在 Day 6 複測。

---

## References

1. 本機實測 2026-12-29：`multipass list`、搜尋檔案；從教材取出作答的 script 和 YAML，以假的 `multipass` 執行兩次，並在 `lab`（cloud-init 26.2）執行 `cloud-init schema`；`ls -l /etc/sysctl.d/`；用已存在的名稱執行 `multipass launch`
2. Kubernetes — Creating a cluster with kubeadm > Network setup（"Changing these IP addresses would require signing new certificates and restarting the affected components"），https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/create-cluster-kubeadm/
3. Kubernetes — Container Runtimes > Enable IPv4 packet forwarding，https://kubernetes.io/docs/setup/production-environment/container-runtimes/
4. cloud-init — Module reference（`manage_etc_hosts`、`write_files`），https://docs.cloud-init.io/en/latest/reference/modules.html
5. Kubernetes — kubelet `--node-ip`（"If unset, kubelet will use the node's default IPv4 address"），https://kubernetes.io/docs/reference/command-line-tools-reference/kubelet/
