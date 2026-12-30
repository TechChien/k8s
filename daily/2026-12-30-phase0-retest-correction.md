# Phase 0 複測：訂正

日期：2026-12-30
題目與作答：[[2026-12-29-phase0-retest]] ｜ 路線圖：[[00-k8s-roadmap]]

判定標記：✅ 正確　⚠️ 方向對，但不完整或有錯　❌ 錯誤或不會

---

## 總覽：35 小題，20✅ 9⚠️ 6❌ → **未通過**

| 通過條件 | 結果 |
|---|---|
| ✅ 達到 28 題 | ❌ 20 題 |
| ★ 題沒有 ❌ | ❌ Q4(a)、Q13(c) |

依照規則，**只補錯的題目，不重來**。補考在本文最後。

| 題 | (a) | (b) | (c) | 差在哪裡 |
|---|---|---|---|---|
| 1. containerd 失敗 | ⚠️ | ❌ | — | `-k` 是看 kernel，要用 `-u containerd` |
| 2. 啟動＋開機啟動 | ✅ | — | — | |
| 3. `/var` 95% | ⚠️ | ⚠️ | ⚠️ | `-s` 衝突；漏了「已刪除」；不是競態 |
| 4. ★ 檢查 script | ❌ | ✅ | ✅ | 沒找到少了 `do`，還多了一個新的錯 |
| 5. SNAT / DNAT | ✅ | ✅ | — | |
| 6. ★ 四個後端 | ✅ | — | — | |
| 7. ping ClusterIP | ✅ | ✅ | — | |
| 8. `dig db` | ❌ | ✅ | — | 實際查的是 `db.` |
| 9. 憑證驗證失敗 | ✅ | — | — | |
| 10. container 和 VM | ✅ | ✅ | — | |
| 11. 137 | ⚠️ | ⚠️ | ✅ | OOM 也是 SIGKILL；欄位是 `Reason` |
| 12. CPU 限速 | ✅ | — | — | 欄位拼字 |
| 13. ★ 三種情況 | ✅ | ✅ | ❌ | container 會被**重啟** |
| 14. ★ worker 連不到 | ✅ | ⚠️ | — | 指令不能執行 |
| 15. DHCP、hosts 模板 | ✅ | ✅ | — | |
| 16. `sysctl -w` | ❌ | ❌ | — | 不知道 |
| 17. ★ etcd | ⚠️ | ✅ | — | 寫的是容錯公式，不是 quorum |
| 18. 冪等 | ⚠️ | — | — | 名詞對，理由錯 |

### 觀察到的模式

1. **很多舊弱點補起來了**：機率算式（Q6）、ping ClusterIP 的理由（Q7）、`if` 沒有 `else` 回傳 0（Q4b、c）、`cpu.stat` 才是證據（Q12）、重開機後 IP 換了（Q14a）、hosts 模板的原因（Q15b）。這些以前都是 ⚠️ 或 ❌。35 題也全部有作答。
2. **沒有一題標「已執行」**。Q1(b)、Q3(a)、Q4(a)、Q14(b) 執行一次就會發現錯。Q4 連執行都不用，`bash -n check.sh` 就會報錯。Day 3、5、6 都是同一個問題，**這是現在最該改的習慣**。
3. **同一個觀念再次出錯**：`1/FAILURE`、已刪除的檔案、`for` 的 `do`、container 重啟和 Pod 移除的分別（Day 3）；137 的兩種原因（Day 2）；`sysctl -w` 要重新讀值、`dig` 不套用 `search`（Day 4）；冪等的理由（Day 5）。

---

## A. Linux 與 Bash

### Q1 containerd 啟動失敗

**(a) ⚠️**
> 你的答案：程序啟動失敗

相反，**程式有跑起來**，是它自己以 exit code 1 結束。真的跑不起來（檔案不存在、沒有執行權限）會是 `203/EXEC` [1]。
分清楚的好處：`1/FAILURE` 表示程式通常有機會留下訊息，所以下一步是看**它自己的 log**。

**(b) ❌**
> 你的答案：journalctl -k

`-k` 只看 **kernel** 的訊息 [2]。要看某個 service，用 `-u`：
```bash
sudo journalctl -u containerd --no-pager | tail -30
```
用一個故意失敗的 service 實測 [3]：

| 指令 | 有沒有看到程式印的錯誤 |
|---|---|
| `journalctl -u zz-retest` | ✅ `my-own-error bad config` |
| `journalctl -k` | 0 筆 |

記法：**`-u` = unit（service）；`-k` = kernel（OOM 才看這裡）**。你在 Q11(c) 的 `-k` 用對了。

### Q2 ✅ 一般使用者要加 `sudo`

### Q3 `/var` 95%

**(a) ⚠️**
> 你的答案：du -sh --max-depth=2 /var

`-s` 是「只顯示總計」，和 `--max-depth=2` 衝突 [4]。實測**沒有列出任何大小**，`rc=1` [3]：
```
du: warning: summarizing conflicts with --max-depth=2
```
拿掉 `-s`，再排序：
```bash
sudo du -xh --max-depth=2 /var | sort -rh | head
```

**(b) ⚠️**
> 你的答案：可能是程序未結束，lsof +aL1 file

少了最重要的一半：檔案**已經被刪除**，但程序還開著它 [5]。程序還在跑、檔案也還在，是正常情況，`du` 算得到。

`lsof` 後面要放**掛載點**，不是檔案。檔案已經刪了，沒辦法指定 [3]：

| 指令 | 結果 |
|---|---|
| `lsof +aL1 .../app.log` | `status error ... No such file or directory` |
| `lsof +aL1 <掛載點>` | ✅ `python3 31885 ... app.log (deleted)` |

這題的指令：`sudo lsof +aL1 /var`。如果 `/var` 不是獨立的掛載點，就用 `/`。

**(c) ⚠️**
> 你的答案：直接rm可能造成競態，導致資源無法釋放(猜)；cat /dev/null > log

做法對，「空間不會釋放」也猜對了。但原因不是競態（競態是結果取決於誰先誰後），這裡**每次都會發生**：`rm` 只刪掉檔名，程序還開著檔案，空間就不會還 [5]。這就是 (b) 的原因。實測 [3]：

| 動作 | 使用率 |
|---|---|
| 寫入 50MB | 48% |
| `cat /dev/null > app.log` | **0%** |
| `rm app.log` | **48%，沒變** |
| 再停掉程序 | 0% |

### Q4 ★ 檢查 script

**(a) ❌** 有兩個分開的問題。

**1. 沒找到語法錯誤。** 錯在 `for` 那行少了 `do` [6]。只改 `ping` 那行，仍然不能執行 [3]：
```
r: line 3: syntax error near unexpected token `if'
```
Bash 說的是第 3 行，因為它讀到那裡才發現 `do` 沒出現。**看到 `unexpected token`，要往前一行找。**

**2. 新的錯：`2&>1`。** 正確是 `2>&1`。`&>1` 的意思是「輸出都寫進名叫 `1` 的檔案」[7]，前面的 `2` 變成 `ping` 的參數。實測，補上 `do` 之後 [3]：

| 版本 | 兩台都通 | `w1` 不通 |
|---|---|---|
| 你的版本 + `do` | `rc=1` ← **都通也說失敗** | `rc=1` |
| 再把 `2&>1` 改成 `2>&1` | `rc=0` | `rc=1` ✅ |

目錄裡還多了一個檔案 `1`，內容是 `ping` 的錯誤訊息。

原題的 `ping ... && ok=...` 本來就能用，只要補 `do`。加上 (c) 的完整版本：
```bash
ok=0
for h in cp1 w1; do
  ping -c1 -W1 "$h" >/dev/null 2>&1 && ok=$((ok+1))
done
[ "$ok" -eq 2 ]
```

**(b) ✅** 實測 `rc=0` [3]。後果再說具體一點：`check.sh && kubeadm join` 會照樣執行 join。
**(c) ✅**

---

## B. 網路

### Q5、Q6 ★、Q7 全對

Q6 的 1/4、1/3、1/2、不寫，算式也對。這是 Day 4 唯一的 ❌，已經補起來。

### Q8 `dig +short db` 沒有結果

**(a) ❌**
> 你的答案：db.cluster.local

`dig` 預設**不套用 `search`** [8]，所以查的就是 `db.`。你寫的是「有套用」才會出現的樣子，而且就算有套用，第一個也是 `db.<namespace>.svc.cluster.local`。實測送出的查詢 [3]：

| 指令 | 實際查詢的名稱 |
|---|---|
| `dig db` | `db.` |
| `dig +search db`（search 是 `default.svc.cluster.local`） | `db.default.svc.cluster.local.` |

**(b) ✅** 你知道要加 `+search`，(a) 就是它的原因。

### Q9 ✅

實測 curl 8.5.0 對三種原因的訊息不一樣，看訊息就能分辨 [3]：

| 原因 | curl 訊息 |
|---|---|
| CA 不受信任（自簽） | `self-signed certificate` |
| 憑證過期 | `certificate has expired` |
| IP 不在 SAN | `no alternative certificate subject name matches target host name` |

---

## C. Container

### Q10 全對

### Q11 137

**(a) ⚠️**
> 你的答案：oom , signal kill

和 Day 2 Q3 一樣。**OOM 本身就是被 SIGKILL**，所以這兩個不是並列的原因。137 = 128 + 9，已經告訴你是 SIGKILL，要答的是**誰送的**：

| 誰送的 | 為什麼 |
|---|---|
| kernel | 超過 memory limit（OOM）[9] |
| container runtime | 停止 Pod 時，等滿 grace period 還沒結束 [10] |

**(b) ⚠️**
> 你的答案：OOMKilled

這是**值**，題目問的是**欄位**：`kubectl describe pod` 的 `Last State` → **`Reason`**。`Reason` 是 `OOMKilled` 就是第一種 [9]。

**(c) ✅**

### Q12 ✅

檔案和觀念都對。正確拼字是 `nr_periods`、`nr_throttled` [11]。看 `nr_throttled` 有沒有**持續增加**。

### Q13 ★ 三種情況

(a) ✅ (b) ✅

**(c) ❌**
> 你的答案：Pod停止

Pod **不會停止**。`restartPolicy` 預設是 `Always` [12]，kubelet 會在**同一個 Pod 裡**一直重啟 container：
- 每次等更久：10 秒、20 秒、40 秒……最多 5 分鐘 [12]
- 看到的現象：`CrashLoopBackOff`，`RESTARTS` 一直增加，**Pod 名字不變**
- 就算程式是正常結束（exit 0）也一樣會重啟，因為是 `Always`

| 誰不見了 | 誰處理 | 結果 |
|---|---|---|
| 單獨的 Pod | 沒有人 | 消失 |
| Deployment 的 Pod | ReplicaSet [15] | **新的 Pod**，名字不同 |
| Pod 裡的 container | kubelet | **同一個 Pod**，重啟 container |

Phase 1 之後你會一直看到 `CrashLoopBackOff`，所以這題是 ★。

---

## D. 環境與分散式

### Q14 ★ worker 連不到 control plane

**(a) ✅** IP 改變，答對了。補充順序：
1. **先遇到的是 IP**：worker 還在連舊的 IP，那裡已經沒有 cp1，還沒走到驗證憑證就失敗了。
2. **之後才是憑證**：把設定改成新的 IP，才會遇到新 IP 不在 SAN 裡，要重簽 [13]。

**(b) ⚠️**
> 你的答案：ip dev eth0(完整指令沒有記)

實測 `Object "dev" is unknown` [3]。少了 `addr show` [16]：
```bash
ip -br addr show dev eth0      # 在 cp1：現在的 IP
```
只看現在的 IP 還不夠，要和 worker 設定裡的 IP **比對**，兩個不同才是證據：
```bash
sudo grep server: /etc/kubernetes/kubelet.conf     # 在 worker：它要連哪個 IP [17]（叢集還沒建，未實測）
```

### Q15 全對

(b) 設定的名稱是 `manage_etc_hosts` [18]。

### Q16 `sysctl -w` 印出 1，但 Pod 還是不通

**(a) ❌ (b) ❌**
> 你的答案：不知道

**(a)** 最可能是**沒有加 `sudo`，其實沒改成功**。題目的指令前面就沒有 `sudo`。`sysctl` 會先印一行 `permission denied`，但接著照樣印出你要的值，還回傳 0。

Day 4（[[2026-12-28-day4-correction]]）測過「想改成 1，實際還是 0」。這次 `lab` 目前是 1，所以反過來測，想改成 0 [3]：
```
$ sysctl -w net.ipv4.ip_forward=0
sysctl: permission denied on key "net.ipv4.ip_forward", ignoring
net.ipv4.ip_forward = 0        ← 印出來的
rc=0
$ sysctl net.ipv4.ip_forward
net.ipv4.ip_forward = 1        ← 實際的
```

**(b)** 重新讀一次：
```bash
sysctl net.ipv4.ip_forward            # 或 cat /proc/sys/net/ipv4/ip_forward
```
如果讀出來真的是 1，才往別的方向查（路由、CNI）。

### Q17 ★ etcd 5 台

**(a) ⚠️**
> 你的答案：floor((n-1)/2) -> 2

可以壞 2 台 ✅。但這是**容錯數**的公式，題目問的是 **quorum**：
```
quorum = floor(n/2) + 1 = floor(5/2) + 1 = 3        [14]
可壞   = n − quorum     = 5 − 3 = 2
```
quorum 是「至少要活著幾台」。etcd 故障時，你要先數的就是這個數字。

**(b) ✅** 6 台的 quorum 是 4，一樣只能壞 2 台。

### Q18 冪等

**⚠️**
> 你的答案：避免重複啟動同一個ip設定的VM，冪等部署，避免重複部署。

名詞「冪等」對 ✅。理由和 Day 5 Q7(b) 一樣還是偏了：Multipass 本來就不允許同名的 VM（Day 5 實測，[[2026-12-29-day5-correction]]），不會真的重複建立。

真正的好處是**失敗後可以直接重跑**。第 2 台失敗，修好後再執行一次：
- 有跳過：第 1 台 `skip`，從第 2 台繼續。
- 沒跳過：第 1 台就因為「已經存在」報錯停止，**永遠走不到第 2 台**。

---

## 一定要記住的六句話

1. **`journalctl -u` 看 service，`-k` 看 kernel。**
2. **`for ... ; do`；`2>&1`。** 寫完先跑 `bash -n`，再實際執行。
3. **`rm` 只刪檔名**，程序還開著，空間就不會還。
4. **container 自己結束 → 同一個 Pod 重啟 → `CrashLoopBackOff`。**
5. **`sysctl -w` 印出的不是證據**，重新讀一次才是。
6. **quorum = floor(n/2) + 1**，是至少要活著的台數。

---

## 補考（只考這次的 ⚠️ / ❌，共 15 小題）

**規則**：不看上面。**標 🖥 的一定要在 `lab` 執行，並貼上輸出**，沒貼輸出最多算 ⚠️。
**通過標準**：✅ 達到 **12 題**，而且 ★ 沒有 ❌。通過就進 Phase 1。

1. `kubelet` 顯示 `status=1/FAILURE`，`containerd` 顯示 `status=203/EXEC`。
   (a) 哪一個程式有真的跑起來？你怎麼知道？kubectl 有跑起來，containerd 沒有友
   (b) 🖥 寫出只看 `ssh` 這個 service 最近 20 行 log 的指令。 journalctl -u ssh --no-pager | tail -n 20
```
Dec 30 20:47:21 lab sshd[31249]: pam_unix(sshd:session): session opened for user ubuntu(uid=1000) by ubuntu(uid=0)
Dec 30 20:49:08 lab sshd[31352]: Accepted publickey for ubuntu from 10.97.0.1 port 55132 ssh2: RSA SHA256:VBVR9c3LZu6dW9mlyNZFE7ebpX53vcfPCxMrDrQ0emo
Dec 30 20:49:08 lab sshd[31352]: pam_unix(sshd:session): session opened for user ubuntu(uid=1000) by ubuntu(uid=0)
Dec 30 20:49:09 lab sshd[31352]: pam_unix(sshd:session): session closed for user ubuntu
Dec 30 20:49:31 lab sshd[31419]: Accepted publickey for ubuntu from 10.97.0.1 port 55167 ssh2: RSA SHA256:VBVR9c3LZu6dW9mlyNZFE7ebpX53vcfPCxMrDrQ0emo
Dec 30 20:49:31 lab sshd[31419]: pam_unix(sshd:session): session opened for user ubuntu(uid=1000) by ubuntu(uid=0)
Dec 30 20:49:31 lab sshd[31419]: pam_unix(sshd:session): session closed for user ubuntu
Dec 30 20:49:31 lab sshd[31470]: Accepted publickey for ubuntu from 10.97.0.1 port 55169 ssh2: RSA SHA256:VBVR9c3LZu6dW9mlyNZFE7ebpX53vcfPCxMrDrQ0emo
Dec 30 20:49:31 lab sshd[31470]: pam_unix(sshd:session): session opened for user ubuntu(uid=1000) by ubuntu(uid=0)
Dec 30 20:49:31 lab sshd[31473]: Accepted publickey for ubuntu from 10.97.0.1 port 55174 ssh2: RSA SHA256:VBVR9c3LZu6dW9mlyNZFE7ebpX53vcfPCxMrDrQ0emo
Dec 30 20:49:31 lab sshd[31472]: Accepted publickey for ubuntu from 10.97.0.1 port 55172 ssh2: RSA SHA256:VBVR9c3LZu6dW9mlyNZFE7ebpX53vcfPCxMrDrQ0emo
Dec 30 20:49:31 lab sshd[31472]: pam_unix(sshd:session): session opened for user ubuntu(uid=1000) by ubuntu(uid=0)
Dec 30 20:49:31 lab sshd[31473]: pam_unix(sshd:session): session opened for user ubuntu(uid=1000) by ubuntu(uid=0)
Dec 30 20:49:31 lab sshd[31477]: Accepted publickey for ubuntu from 10.97.0.1 port 55175 ssh2: RSA SHA256:VBVR9c3LZu6dW9mlyNZFE7ebpX53vcfPCxMrDrQ0emo
Dec 30 20:49:31 lab sshd[31477]: pam_unix(sshd:session): session opened for user ubuntu(uid=1000) by ubuntu(uid=0)
Dec 30 20:49:35 lab sshd[31919]: Accepted publickey for ubuntu from 10.97.0.1 port 55177 ssh2: RSA SHA256:VBVR9c3LZu6dW9mlyNZFE7ebpX53vcfPCxMrDrQ0emo
Dec 30 20:49:35 lab sshd[31919]: pam_unix(sshd:session): session opened for user ubuntu(uid=1000) by ubuntu(uid=0)
Dec 30 20:49:35 lab sshd[31919]: pam_unix(sshd:session): session closed for user ubuntu
Dec 30 22:02:32 lab sshd[32065]: Accepted publickey for ubuntu from 10.97.0.1 port 58790 ssh2: RSA SHA256:VBVR9c3LZu6dW9mlyNZFE7ebpX53vcfPCxMrDrQ0emo
Dec 30 22:02:32 lab sshd[32065]: pam_unix(sshd:session): session opened for user ubuntu(uid=1000) by ubuntu(uid=0)
```

2. (a) 🖥 列出 `/usr` 下兩層內最大的 5 個目錄。 du -xh --max-depth=2 /usr | sort -rh | head -n 5
```
1.8G    /usr
890M    /usr/lib
330M    /usr/bin
278M    /usr/share
262M    /usr/lib/x86_64-linux-gnu
```
   (b) 同事把 40GB 的 `/var/log/app.log` 用 `rm` 刪了，`df` 沒有下降。原因是什麼？寫出找到兇手的指令。因為文件刪除，但是程序還占住。 sudo lsof +aL1 /var/log/app.log
   (c) 這個現象是「偶爾發生」還是「每次都會」？為什麼？每次都會，我只清楚du 跟 df 統計對象不同，確切原因不清楚
3. ★ 🖥 改正這支 script（有兩個錯），讓它在全部通過時 exit 0，否則 exit 1。`127.0.0.1` 和 `127.0.0.2` 都要測，再把其中一個換成 `192.0.2.1` 測一次。
   ```bash
   #!/bin/bash
   ok=0
   for ip in 127.0.0.1 127.0.0.2
   do
     ping -c1 -W1 "$ip" >/dev/null 2&>1 && ok=$((ok+1))
   done
   [ "$ok" -eq 2 ]
   ```
4. 🖥 在 `lab` 執行 `dig cache`，它實際查詢的名稱是什麼？ cache.
   從輸出的哪一段看出來？
```
;; OPT PSEUDOSECTION:
; EDNS: version: 0, flags:; udp: 65494
;; QUESTION SECTION:
;cache.                         IN      A
```

5. 兩個 container 都是 137。A 的 `Reason` 是 `OOMKilled`，B 的是 `Error`，而且 B 當時正在被刪除。
   (a) A、B 分別是誰送的 SIGKILL？為什麼送？都是kernel，一個OOM，一個原因需要查，使用 journalctl -k
   (b) `Reason` 在 `kubectl describe pod` 的哪一段？Status
6. ★ Deployment 有 3 個 Pod，image 裡的程式每次印出 `done` 後就 exit 0。5 分鐘後執行 `kubectl get pods`，你會看到幾個 Pod、什麼狀態、`RESTARTS` 是多少（大概）？Pod 的名字會變嗎？3 個，Starting，不會算， 名稱不會變
7. 🖥 寫出只顯示 `eth0` 位址的指令。ip -br addr show dev eth0
```
eth0             UP             10.97.0.142/24 metric 100 fe80::5054:ff:fed8:3613/64
```
8. 🖥 不加 `sudo`，把 `vm.swappiness` 改成 5。
   (a) 畫面說改成多少？exit code 是多少？5 , exit code=0
```
sysctl: permission denied on key "vm.swappiness", ignoring
vm.swappiness = 5
```
   (b) 用什麼證明真正的值？ sysctl vm.swappiness
   ```
   vm.swappiness = 60
   ```
9. ★ etcd 有 7 台。寫出 quorum 的公式並代入數字，再算可以壞幾台。
```
Q = floor(N/2) + 1

7 - Q = 3 (可以壞的數量) 
```
10. `mk-nodes.sh` 建好 `cp1` 後，`w1` 下載逾時失敗。你修好網路後重跑。「已存在就跳過」拿掉的話，會停在哪一台？停在cp1

> 訂正：[[2026-12-30-phase0-makeup-correction]]（8✅ 5⚠️ 2❌，未通過；剩 7 小題）

---

## References

1. systemd.exec(5) — Process Exit Codes，https://man7.org/linux/man-pages/man5/systemd.exec.5.html
2. journalctl(1) — `-u`、`-k`（"Show only kernel messages"），https://man7.org/linux/man-pages/man1/journalctl.1.html
3. 本機實測 2026-12-30，`lab`（Ubuntu 24.04、curl 8.5.0、OpenSSL 3.0.13）：故意失敗的暫時 service；`du -sh --max-depth=2 /var`；100MB tmpfs 上寫入、清空、刪除；作答的 script 以 `127.0.0.1`、`127.0.0.2` 代表連得到，`192.0.2.1` 代表連不到；`dig` 用 `+question` 顯示查詢名稱，search 用 `+domain=` 指定；自製憑證測試 SAN 不符、過期、自簽；以使用者 `ubuntu` 執行 `sysctl -w`。測試檔案都已清除
4. du(1) — `-s`、`-d`（"--max-depth=0 is the same as --summarize"），https://man7.org/linux/man-pages/man1/du.1.html
5. unlink(2)（"the file will remain in existence until the last file descriptor referring to it is closed"），https://man7.org/linux/man-pages/man2/unlink.2.html ；lsof(8) — `+L`、`-a`，https://man7.org/linux/man-pages/man8/lsof.8.html
6. GNU Bash Manual — Looping Constructs（"for name [ [in words …] ; ] do commands; done"），https://www.gnu.org/software/bash/manual/html_node/Looping-Constructs.html
7. GNU Bash Manual — Redirections（`&>word` "is semantically equivalent to >word 2>&1"），https://www.gnu.org/software/bash/manual/html_node/Redirections.html ；ping(8) — SYNOPSIS（目的地前面可以有多個 `hop`），https://man7.org/linux/man-pages/man8/ping.8.html
8. BIND 9 — dig(1) `+search`（"The search list is not used by default"），https://bind9.readthedocs.io/en/latest/manpages.html
9. Kubernetes — Resource Management for Pods and Containers（memory limit 由 kernel OOM 執行；`Reason: OOMKilled`、`Exit Code: 137`），https://kubernetes.io/docs/concepts/configuration/manage-resources-containers/
10. Kubernetes — Termination of Pods > Pod Termination Flow，https://kubernetes.io/docs/concepts/workloads/pods/pod-termination/
11. Linux kernel — Control Group v2 > `cpu.stat`，https://docs.kernel.org/admin-guide/cgroup-v2.html
12. Kubernetes — Pod Lifecycle（"The default value is Always."；"the kubelet restarts them with an exponential backoff delay (10s, 20s, 40s, …), that is capped at 300 seconds (5 minutes)"），https://kubernetes.io/docs/concepts/workloads/pods/pod-lifecycle/
13. Kubernetes — Creating a cluster with kubeadm > Network setup（"Changing these IP addresses would require signing new certificates and restarting the affected components"），https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/create-cluster-kubeadm/
14. etcd v3.5 FAQ（"For a cluster with n members, quorum is (n/2)+1."），https://etcd.io/docs/v3.5/faq/
15. Kubernetes — ReplicaSet（"maintain a stable set of replica Pods running at any given time"），https://kubernetes.io/docs/concepts/workloads/controllers/replicaset/
16. ip-address(8) — `ip address show dev IFNAME`，https://man7.org/linux/man-pages/man8/ip-address.8.html
17. Kubernetes — Configuring each kubelet in your cluster using kubeadm（"The KubeConfig file with the unique kubelet identity is /etc/kubernetes/kubelet.conf."），https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/kubelet-integration/
18. cloud-init — Module reference（`manage_etc_hosts`），https://docs.cloud-init.io/en/latest/reference/modules.html
