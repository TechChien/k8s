# Day 4 — NAT 與 DNS：驗收題訂正

日期：2026-12-28
題目與教材：[[2026-12-28-day4-nat-dns]] ｜ 路線圖：[[00-k8s-roadmap]]

判定標記：✅ 正確　⚠️ 方向對，但不完整或有錯　❌ 錯誤

---

## 總覽：19 小題，13✅ 5⚠️ 1❌（預測 9 題對 8 題）

| 題 | (a) | (b) | (c) | 差在哪裡 |
|---|---|---|---|---|
| 1. SNAT / DNAT | ✅ | ✅ | ✅ | |
| 2. 沒有回應 | ✅ | ✅ | ✅ | |
| 3. `ip_forward` | ✅ | ⚠️ | ✅ | 少了 `sudo`，而且失敗時看起來像成功 |
| 4. ping ClusterIP | ⚠️ | ⚠️ | — | 理由錯了；指令沒寫完整 |
| 5. 三個後端 | ❌ | ✅ | — | 第二條應該是 **1/2** |
| 6. Pod 被刪除 | ✅ | ✅ | ✅ | |
| 7. DNS | ⚠️ | ✅ | ⚠️ | 第三個名稱抄錯；漏看 `search` 的提示 |

### 觀察到的模式

1. **Day 3 最大的缺口補起來了**：Q6 清楚答出是「取代」，不是「重啟」。SNAT / DNAT 也從「不會」變成 Q1、Q2 全對。
2. **算式沒有照規則推**：Q5 只寫了 1/3，沒有算「走到第二條的還剩多少」。
3. **結論對，理由錯**：Q4(a)。面試或排錯時，錯的理由會把你帶去查錯的地方。

---

## 預測

只有實驗 4 的 C 猜錯：`www.example.com.` 是 **1 次**，不是 2 次。結尾的點表示這已經是完整名稱，不接 `search`，直接查一次 [1]。Q7(b) 你已經答對，代表觀念修正了。

---

## Q1、Q2 全對

Q2(a) 補一個精確說法：POSTROUTING 這個 chain 一直都在，缺的是裡面的 **MASQUERADE 規則**。

## Q3 `ip_forward`

(a) ✅ 把 node 當路由器，幫別人轉送封包

**(b) ⚠️**
> 你的答案：sysctl -w net.ipv4.ip_forward=1

參數正確，但少了 `sudo`。用一般使用者執行，實測 [1]：
```
sysctl: permission denied on key "net.ipv4.ip_forward", ignoring
net.ipv4.ip_forward = 1        ← 看起來成功
rc=0                           ← exit code 也說成功
now=0                          ← 實際上沒有改
```
它有印一行 `permission denied`，但接著照樣印出新值、回傳 0，很容易漏看；script 只檢查 exit code 時更是完全抓不到。所以要重新讀一次值：
```bash
sudo sysctl -w net.ipv4.ip_forward=1
sysctl net.ipv4.ip_forward               # 證據：預期 = 1
```

(c) ✅ 不會。要持久化，就寫進 `/etc/sysctl.d/`。這是官方文件的做法 [2]，Phase 1 會用到：
```bash
echo 'net.ipv4.ip_forward = 1' | sudo tee /etc/sysctl.d/k8s.conf
sudo sysctl --system                     # 立刻套用
```

## Q4 「ping ClusterIP 不通，所以 Service 壞了」

**(a) ⚠️**
> 你的答案：不對，ping不通不代表服務異常，可能是DNAT有問題

結論對，理由錯。**DNAT 完全正常時，ping 也不會通**：規則只處理 Service 的 **clusterIP + port** [3]，而 ping 用的是 ICMP，沒有 port，不會中任何規則。實測同一個 Service [1]：

| 測試 | 結果 |
|---|---|
| `curl http://10.96.0.100` | `ok` |
| `ping 10.96.0.100` | 100% packet loss |

所以 ping 的結果**不能告訴你任何事**，不能拿來懷疑 DNAT。（這裡說的是 iptables 模式。）

**(b) ⚠️**
> 你的答案：curl

工具對，但題目問怎麼測試，要寫出測什麼：
```bash
curl -m2 http://<ClusterIP>:<port>       # 沒回應時，再直接測 Pod
curl -m2 http://<PodIP>:<targetPort>     # Pod 通、Service 不通 → 問題在 Service 這一層
```

## Q5 三個後端各 1/3

**(a) ❌**
> 你的答案：1/3=0.33

第一條是 1/3 沒錯，但規則由上往下比對，第二條**只會看到第一條沒中的封包** [8][9]，所以要重新算：

| 規則 | 走到這裡的 | probability | 分到的 |
|---|---|---|---|
| 1 | 1 | **1/3** | 1 × 1/3 = 1/3 |
| 2 | 1 − 1/3 = 2/3 | **1/2** | 2/3 × 1/2 = 1/3 |
| 3 | 2/3 − 1/3 = 1/3 | 不用寫（等於 1） | 1/3 |

前兩條都寫 0.33 會怎樣？第二條只分到 2/3 × 1/3 = 22%，剩下的 44% 全部落到第三條。各送 1200 個連線實測 [1]：

| 設定 | 後端 1 | 後端 2 | 後端 3 |
|---|---|---|---|
| 1/3、1/3 | 391（33%） | 254（21%） | **555（46%）** |
| 1/3、1/2 | 432（36%） | 400（33%） | 368（31%） |

**通則：第 i 條 = 1 ÷（剩下的後端數，包含自己）**。4 個後端就是 1/4、1/3、1/2、不寫。kube-proxy 的原始碼也是這樣算：`probability(numEndpoints-i)`，也就是 `1.0/n` [4]。

**(b) ✅** 不用，前兩條沒命中的都會落到第三條。

## Q6 全對

(a) 補充是誰做的：Deployment 底下的 **ReplicaSet**，負責維持指定數量的 Pod [5]。
(c) kube-proxy ✅

## Q7 DNS

**(a) ⚠️** 數量、順序都對，但第三個名稱抄錯了：
> 你的答案：api.github.**local**.cluster.local

規則是「**原本的名稱原封不動**，後面接上 search」[10]。實測送出的查詢 [1]：
```
api.github.com.default.svc.cluster.local.
api.github.com.svc.cluster.local.
api.github.com.cluster.local.
api.github.com.
```

**(b) ✅** `api.github.com.`

**(c) ⚠️**
> 你的答案：my-svc 的 ip在 /etc/hosts，dig 預設直接問dns

這種情況有可能，也確實是實驗 4-2 看到的（一般程式照 `nsswitch.conf` 先查 `/etc/hosts` [11]）。但 K8s 的 Service 名稱是由 **DNS** 提供的 [6]，所以在 Pod 裡更可能的原因是提示說的：**`dig` 預設不套用 `search`** [7]。只有 DNS、沒有 `/etc/hosts` 記錄時，實測 [1]：

| 指令 | 實際查詢的名稱 | 結果 |
|---|---|---|
| `dig +short my-svc` | `my-svc.` | 沒有輸出 |
| `dig +search +short my-svc` | `my-svc.default.svc.cluster.local.` | `10.96.0.100` |
| `getent ahostsv4 my-svc`（一般程式） | `my-svc.default.svc.cluster.local.` | `10.96.0.100` |

在 Pod 裡用 `dig` 查 Service，要加 `+search` 或寫完整名稱，不然會誤以為 DNS 壞了。

---

## 一定要記住的四句話

1. **iptables 由上往下比對，第 i 條的機率 = 1 ÷ 剩下的後端數。**
2. **ClusterIP 用 `curl <IP>:<port>` 測**；在 iptables 模式下 ping 不通是正常的，不能證明任何事。
3. **`dig` 不看 `/etc/hosts`，也不套用 `search`**；要模擬程式的行為，用 `getent`。
4. **改完設定要重新讀一次值**：`sysctl -w` 沒有權限時，會先印一行 `permission denied`，但接著照樣印出新值、回傳 0。

Q3(b)、Q4(a)、Q5(a)、Q7(c) 會在 Day 6 複測。

---

## References

1. 本機實測 2026-12-28，`lab`（Ubuntu 24.04、iptables 1.8.10 nf_tables、procps-ng 4.0.4）：在獨立的 network namespace 中，用 OUTPUT chain 做 DNAT，並用自製的 DNS server 記錄收到的查詢；`sysctl` 另以使用者 `ubuntu` 執行。隨機分配的次數每次都會不同
2. Kubernetes — Container Runtimes > Enable IPv4 packet forwarding（"sysctl params required by setup, params persist across reboots"），https://kubernetes.io/docs/setup/production-environment/container-runtimes/
3. Kubernetes — Virtual IPs and Service Proxies（"capture traffic to the Service's clusterIP and port, and redirect that traffic to one of the Service's endpoints"），https://kubernetes.io/docs/reference/networking/virtual-ips/
4. Kubernetes 原始碼 release-1.38 — `pkg/proxy/iptables/proxier.go`（`computeProbability`；"The final (or only if n == 1) rule is a guaranteed match."），https://github.com/kubernetes/kubernetes/blob/release-1.38/pkg/proxy/iptables/proxier.go
5. Kubernetes — ReplicaSet（"maintain a stable set of replica Pods running at any given time"），https://kubernetes.io/docs/concepts/workloads/controllers/replicaset/
6. Kubernetes — DNS for Services and Pods，https://kubernetes.io/docs/concepts/services-networking/dns-pod-service/
7. BIND 9 — dig(1) `+search`（"The search list is not used by default"），https://bind9.readthedocs.io/en/latest/manpages.html
8. iptables(8) — TARGETS（規則的比對順序），https://man7.org/linux/man-pages/man8/iptables.8.html
9. iptables-extensions(8) — statistic，https://man7.org/linux/man-pages/man8/iptables-extensions.8.html
10. resolv.conf(5) — `search`、`ndots`，https://man7.org/linux/man-pages/man5/resolv.conf.5.html
11. nsswitch.conf(5)，https://man7.org/linux/man-pages/man5/nsswitch.conf.5.html
