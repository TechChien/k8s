# Day 3 — Node 維運：驗收題訂正

日期：2026-12-28
題目與教材：[[2026-12-27-day3-linux-bash]] ｜ 路線圖：[[00-k8s-roadmap]]

判定標記：✅ 正確　⚠️ 方向對，但不完整或有錯　❌ 錯誤

---

## 總覽：22 小題，11✅ 9⚠️ 2❌（預測 8 題對 7 題）

| 題 | (a) | (b) | (c) | 差在哪裡 |
|---|---|---|---|---|
| 1. kubelet 排錯 | ✅ | ✅ | ⚠️ | `1/FAILURE` 不等於「檔案不存在」 |
| 2. 重開機後沒起來 | ✅ | ✅ | ⚠️ | `enable` 不會現在啟動 |
| 3. swap 又回來 | ✅ | ✅ | ⚠️ | 少了先 `swapoff -a` |
| 4. `df` 和 `du` 對不上 | ⚠️ | ⚠️ | ⚠️ | 漏掉關鍵：**已刪除但還開著** |
| 5. stop 等 90 秒 | ⚠️ | ✅ | ❌ | 刪掉的 Pod 不會「不斷重啟」 |
| 6. 改 Bash | ⚠️ | ✅ | — | `do` 寫成 `then` |
| 7. `node-check.sh` | TODO 1–3 ✅ | TODO 4 ⚠️ | TODO 5 ❌ | **永遠回傳 exit 0** |

### 觀察到的模式

1. **進步很明確**：`journalctl -u` 一字不差（Day 1 寫成 `journal`）；swap 的持久化從「不知道」到答對；Day 2 誤答成「直接送 SIGKILL」的修法，這次答對了。每一小題也都有作答。
2. **三個錯執行一次就會發現**：`lsof +a1L`、`for ... then`、`exit=0`。測試表寫著預期 `exit=1`，對照一下就會看到不同。**寫完要執行，執行完要對照預期。**
3. **會把某次的原因當成通則**：Q1(c) 的「檔案未存在」是實驗那次的原因，不是 `1/FAILURE` 的意思。

---

## Q1 kubelet 排錯

(a) ✅ `systemctl status kubelet`　(b) ✅ `journalctl -u kubelet`

**(c) ⚠️**
> 你的答案：203/EXEC => 檔案不能執行；status=1/FAILURE => 檔案未存在

- `203/EXEC` 正確：systemd 無法執行程式 [1]。查路徑、執行權限、`#!`。`ExecStart` 指的檔案**不存在**時也是這一種。
- `1/FAILURE` 只表示**程式有跑起來，但自己以 exit code 1 結束**，原因可能是任何事。下一步是看 `journalctl -u kubelet` 裡程式自己印的訊息。

## Q2 重開機後 containerd 沒起來

(a) ✅ 沒有 enable（`enable` 是子指令，沒有 `--enable` 這種寫法）
(b) ✅ `systemctl status` 的 `Loaded` 那行會顯示 `disabled`；更直接的是 `systemctl is-enabled containerd`

**(c) ⚠️**
> 你的答案：systemctl enable containerd

只做這個，下次開機會啟動，但**現在還是停的** [2]。要用：
```bash
sudo systemctl enable --now containerd
```

## Q3 swap 又回來

(a) ✅ fstab 在開機時啟用 swap　(b) ✅ `/etc/fstab`

**(c) ⚠️**
> 你的答案：swapon -a，swapon --show 看有沒有結果

少了第一步。重開機後 swap 是開著的，不先關掉，`--show` 一定有東西，會誤以為沒改對：
```bash
sudo swapoff -a       # 1. 先關掉
sudo swapon -a        # 2. 模擬開機
swapon --show         # 3. 預期：沒有任何輸出
```
驗證時要寫出**預期結果**，不要只寫「看有沒有結果」。

## Q4 `df` 100%，`du` 只有 20%

**(a) ⚠️**
> 你的答案：空間被某個程序占用

關鍵是：檔案**已經被刪除，但還有程序開著它**，所以空間沒有釋放 [3]。一般的大檔案 `du` 看得到，不會造成兩邊對不上。這和你唯一猜錯的預測（「刪掉後 `df` 會下降」）是同一個觀念。

**(b) ⚠️**
> 你的答案：lsof +a1L 占用最多的檔案

順序錯了，實測是 `lsof: illegal option character: 1` [4]。正確寫法：
```bash
sudo lsof +aL1 /mnt/d3
```
- 記法：`L1` 是 link count 小於 1，也就是沒有檔名了；`a` 是 AND，限定在後面那個檔案系統 [5]。
- 它列的是「已刪除但還開著」的檔案，不是「占用最多」的檔案。找最大的目錄用 `du`。

**(c) ⚠️**
> 你的答案：找出占用程序，並停止；或是 cat /dev/null > 某個檔案

停掉程序 ✅。第二個方法**只在還沒 `rm` 之前有效**。刪除後檔名已經不存在，`>` 只會建立一個全新的空檔。實測 [4]：

| 動作 | 使用率 |
|---|---|
| `rm app.log` 之後 | 42% |
| `cat /dev/null > app.log` | **42%，沒有變** |
| `: > /proc/<PID>/fd/3`（直接清空程序開著的那個檔案） | 1% |

- `fd/3` 的 3 來自 `lsof` 的 `FD` 欄（`3w`）。
- 處理正在寫入的 log：**一開始就用清空，不要用 `rm`**。

## Q5 stop 每次等 90 秒

**(a) ⚠️**
> 你的答案：SIGTERM 等timeout 90秒，發SIGKILL

這是流程。**原因是 myapp 沒有處理 SIGTERM**，才會等到逾時。從 (b) 看你是懂的，只是把答案寫到下一題去了。

**(b) ✅** 讓 myapp 處理 SIGTERM。

**(c) ❌**
> 你的答案：會發生不斷重啟。

正確答案：**Pod 停在 `Terminating` 約 30 秒**（預設 grace period），app 被 SIGKILL，接著 Pod 被移除 [6]。它不會重啟。三種情況要分清楚：

| 情況 | 會發生什麼 | 看到什麼 |
|---|---|---|
| 刪除單獨的 Pod | 停止後移除，不會回來 | Pod 消失 |
| 刪除 Deployment 管理的 Pod | controller 另外建立一個**新的** Pod 取代 [7] | 名字不同的新 Pod |
| container **自己**一直結束 | kubelet 重啟**同一個 Pod 裡**的 container | `CrashLoopBackOff`，`RESTARTS` 一直增加 |

第二種就是 Day 1 F1 的 reconciliation loop：是「取代」，不是「重啟」。

## Q6 改 Bash

原題（三個錯）：
```bash
nodes = "cp1 w1 w2"      # 錯 1：= 兩邊有空格
for n in $nodes          # 錯 2：少了 do
  echo '$n'              # 錯 3：單引號不會代入變數
done
```

**(a) ⚠️** 錯 1 和錯 3 改對了，但錯 2 補成 `then`，實測 `syntax error near unexpected token 'then'` [4]。正確版本：
```bash
nodes="cp1 w1 w2"
for n in $nodes; do
  echo "$n"
done
```
**(b) ✅** 3 行。而且你保留了 `$nodes` 不加引號，這是對的。

記法：**`for` / `while` 配 `do ... done`；`if` 配 `then ... fi`**。你在 Q7 的 `for` 寫對了，所以是混淆，不是不會。

## Q7 `node-check.sh`

**TODO 1–3 ✅** `swap_off`、`forward_on`、`disk_ok` 都正確。

**TODO 4 ⚠️ 會誤判**
> 你的答案：`check_port() { [ -z "$(ss -tulnp | grep $1)" ]; }`

迴圈正確，6443 被占用時也抓得到。但 `grep 6443` 是找**包含** 6443 的文字，只有 **16443** 被占用時，也會說 6443 被占用（實測）[4]。骨架裡已經有精確比對的 `port_free`，直接用：
```bash
for p in 6443 10250; do
  check "port $p free" port_free "$p"
done
```

**TODO 5 ❌ 失敗時仍然回傳 0**
> 你的答案：
> ```bash
> if [ "$fail" -eq 0 ]; then
>   exit 0
> fi
> ```

這裡只處理了成功的情況。`if` 的條件不成立、又沒有 `else` 時，整個 `if` 的 exit code 是 **0** [8]，所以 script 不管有沒有失敗都回傳 0。在 `lab` 執行你的 script，結果是 `failed: 2`、`exit=0` [4]。

**為什麼嚴重**：exit code 是給**其他程式**看的。Phase 1 如果這樣寫：
```bash
bash node-check.sh && sudo kubeadm init
```
檢查失敗了，`kubeadm init` 還是會照樣執行，整支檢查等於沒有用。

改成一行，放在最後：
```bash
[ "$fail" -eq 0 ]
```
修正版實測 [4]：有失敗時 `exit=1`，全部通過時 `exit=0`。

### 要你動手的部分

你測試用的 `http.server 6443` 還在 `lab` 執行，所以現在會多一個 FAIL。
```bash
pgrep -ax python3                               # 1. 找到 http.server 6443 的 PID
kill <PID>                                      # 2. 關掉它
nano ~/node-check.sh                            # 3. 修正 TODO 4 和 TODO 5
bash ~/node-check.sh; echo "exit=$?"            # 4. 預期 failed: 1、exit=1
```

✅ **已修正並驗證（2026-12-28）**：使用者的輸出是 `failed: 1`，只有 `ip_forward = 1` 為 FAIL；agent 在 `lab` 重跑確認 `exit=1`。

---

## 一定要記住的四句話

1. **`if` 沒有 `else`，條件不成立時回傳 0。** 檢查用的 script，最後一行要讓失敗變成非 0。
2. **`df` 滿、`du` 不大 = 檔案已刪除但還開著** → `lsof +aL1 <掛載點>`。
3. **刪 Pod 是「移除」或「取代」，container 自己結束才是「重啟」。**
4. **驗證時先寫預期，再執行，再對照。**

Q1(c)、Q4、Q5(c)、Q6(a)、TODO 5 會在 Day 6 複測。

---

## References

1. systemd.exec(5) — Process Exit Codes，https://man7.org/linux/man-pages/man5/systemd.exec.5.html
2. systemctl(1) — `enable`（"does not have the effect of also starting any of the units being enabled"），https://man7.org/linux/man-pages/man1/systemctl.1.html
3. unlink(2)（"the file will remain in existence until the last file descriptor referring to it is closed"），https://man7.org/linux/man-pages/man2/unlink.2.html
4. 本機實測 2026-12-28，`lab`（Ubuntu 24.04、lsof 4.95.0）：執行作答的 script 與修正版、只占用 16443 的 port 測試、`for ... then`、`lsof +a1L`、刪除後清空檔案的三種做法
5. lsof(8) — `+L`、`-a`，https://man7.org/linux/man-pages/man8/lsof.8.html
6. Kubernetes — Termination of Pods > Pod Termination Flow，https://kubernetes.io/docs/concepts/workloads/pods/pod-termination/
7. Kubernetes — Pod Lifecycle（"never 'rescheduled' to a different node; instead, that Pod can be replaced by a new, near-identical Pod"；CrashLoopBackOff），https://kubernetes.io/docs/concepts/workloads/pods/pod-lifecycle/
8. GNU Bash Manual — Conditional Constructs（`if` 的 return status："zero if no condition tested true"），https://www.gnu.org/software/bash/manual/html_node/Conditional-Constructs.html
