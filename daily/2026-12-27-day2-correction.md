# Day 2 — Container 底層原理：驗收題訂正

日期：2026-12-27
題目與教材：[[2026-12-23-day2-container-internals]] ｜ 路線圖：[[00-k8s-roadmap]]

判定標記：✅ 正確　⚠️ 方向對，但不完整或有錯　❌ 不會或錯誤

---

## 總覽：3✅ 3⚠️ 1❌

| 題 | 主題 | 結果 | 差在哪裡 |
|---|---|---|---|
| 1 | container 和 VM | ✅ | 可以更明確說「container 就是 host 上的程序」 |
| 2 | OOMKilled 是誰殺的 | ⚠️ | 反駁正確，但沒給出 **node 上**的指令 |
| 3 | 137 的兩種原因 | ⚠️ | 第二種原因太籠統，沒說看哪個欄位 |
| 4 | 同 Pod 的 port 衝突 | ✅ | 可以補上後果 |
| 5 | 變慢但沒重啟 | ⚠️ | throttle 正確，但 `cpu.max` 是設定，不是證據 |
| 6 | 刪 Pod 要等 30 秒 | ❌ | 描述了流程，沒說原因，而且修法方向相反 |
| 7 | 少了 `--mount-proc` | ✅ | — |

### 觀察到的模式

1. **Day 1 的最大缺口補起來了**：C1（不知道 namespace / cgroup）和 C3（以為是 docker engine 殺的）這次都答對。
2. **失分都在題目的後半段**：Q2、Q3、Q5、Q6 的第一層都對，但「用什麼指令」「怎麼分辨」「哪個欄位」「怎麼修」沒有答完整。交卷前先數一下題目問了幾件事，再逐一核對。
3. **設定和證據要分開**：`cpu.max` 告訴你上限是多少，`cpu.stat` 才告訴你有沒有真的撞到上限。排錯時要找的是證據。

---

## Q1 ✅ container 是什麼

> 你的答案：container 共用kernel，使用namespace管看得到，cgroup管能用多少，VM有自己獨立的kernel。

正確。補上主詞會更完整：**container 是 host 上的一般程序**，用 namespace 隔離、用 cgroup 限制資源。

## Q2 ⚠️ 反駁「是 containerd 的 bug」

> 你的答案：kubectl describe pod 看原因，OOMKilled是kernel的行為。

反駁正確。但 `kubectl describe pod` 看到的是 K8s 回報的結果，題目問的是 **node 上的證據**，也就是 kernel log：

```bash
sudo journalctl -k | grep -i "out of memory"     # -k：只看 kernel 訊息 [1]
sudo dmesg | grep -iE 'oom|killed process'
```

`lab` 實際輸出 [2]：
```
kernel: Memory cgroup out of memory: Killed process 8870 (python3) ... anon-rss:102016kB
```

- 開頭是 `kernel:`，表示動手的是 kernel；`Memory cgroup` 表示是 cgroup 到上限。
- `journalctl -k` 預設只看**這次開機**的紀錄 [1]，node 重開過就要加 `-b -1` 看上一次。
- 完整的反駁：「limit 寫在 cgroup，超過時由 kernel 的 OOM 機制終止程序 [3]。node 的 kernel log 有紀錄。先查 app 有沒有 memory leak，或 limit 是不是太低。」

## Q3 ⚠️ exit code 137 的兩種原因

> 你的答案：可能是OOM kill, 也可能是受到 kill signal, 可以看kubectl describe pod.

「受到 kill signal」不算另一種原因，因為 **OOM kill 本身就是送 SIGKILL**。137 = 128 + 9，只說明程序是被 SIGKILL 殺掉的；要回答的是**誰送的、為什麼送**：

| 原因 | 怎麼分辨 |
|---|---|
| 超過 memory limit，被 kernel 殺掉 | `kubectl describe pod` 的 `Last State` → `Reason: OOMKilled` [3]，node 的 kernel log 也有紀錄 |
| 停止 container 時，grace period 到期還沒結束，由 container runtime 送 SIGKILL [4] | `Reason` 不是 `OOMKilled`，kernel log 也沒有對應的 OOM 紀錄；當時 Pod 正在被停止 |

## Q4 ✅ 兩個 container 監聽同一個 port

> 你的答案：因為Pod共用network namespace 所以會有port collision.

原因正確。補上「會發生什麼事」：**後啟動的那個 bind 失敗**。在同一個 network namespace 實測 [2]：
```
OSError: [Errno 98] Address already in use
second exit=1
```
在 K8s 上，這個 container 會因錯誤結束並反覆重啟，顯示 `CrashLoopBackOff` [5]。看到 `Address already in use`，就檢查同一個 Pod 的其他 container。

## Q5 ⚠️ 變慢但沒有重啟

> 你的答案：CPU throttle. cpu.max

CPU limit 造成 throttle ✅。但題目問的是用哪個欄位**證明**：

| 檔案 | 性質 | 看什麼 |
|---|---|---|
| `cpu.max` | **設定** | 上限是多少 |
| `cpu.stat` | **證據** | `nr_throttled`、`throttled_usec` [6] |

- 判斷方式：比較 `nr_throttled / nr_periods`。Day 2 的無窮迴圈是 51/51，每個週期都被限速。
- 這些是累計值，排錯時要隔幾秒看兩次，確認數字**還在增加**。

> **教材的問題**：Day 2 的對照表原本只把 `cpu.max` 列為「cgroup 檔案」，沒有區分設定和證據，容易誤導。已修正。

## Q6 ❌ 每次刪 Pod 都要等 30 秒

> 你的答案：會先發送 signal terminate, 等 30秒後 ，才發signal kill。 直接發 signal kill

你描述的流程正確，但那是**每個 Pod 都有的流程**。正常的 app 收到 SIGTERM 幾秒內就會結束，不會等滿 30 秒。

**真正的原因：SIGTERM 沒有發揮作用。** 兩種最常見的情況：
1. app 是 PID 1，但沒有註冊 SIGTERM handler（實驗 3）。
2. PID 1 是 shell，app 只是它的子程序，**shell 沒有把 signal 轉送給 app**。Dockerfile 的 `ENTRYPOINT` 用 shell form 時就可能這樣 [7]。

第 2 種情況的實測 [2]，同一個有處理 SIGTERM 的 app，只差一個 `exec`：

| 啟動 script | PID 1 | 送 SIGTERM 之後 |
|---|---|---|
| `python3 app.py`（後面還有其他指令） | `sh` | **還活著** |
| `exec python3 app.py` | `python3` | `app: got TERM, cleanup` → 正常結束 |

**修法**（讓 app 收到並處理 SIGTERM）：
1. app 註冊 SIGTERM handler：停止接新請求 → 做完手上的 → 結束。
2. Dockerfile 用 exec form，讓 app 自己當 PID 1：
   ```dockerfile
   ENTRYPOINT ["node", "server.js"]     # ✅ exec form
   # ENTRYPOINT node server.js          # ❌ shell form
   ```
3. 一定要用啟動 script 時，最後一行寫 `exec node server.js`。

**為什麼不能「直接發 SIGKILL」**：SIGKILL 無法被攔截，app 沒機會清理，處理到一半的請求會中斷。這只是把等待時間藏起來，問題還在。

`kubectl delete pod --grace-period=0 --force` 也不是修法。官方警告：它不會等待確認程序已經停止，**程序可能繼續在叢集裡執行** [4]。只有在 Pod 卡住、確定後果時才用。

如果清理工作真的需要超過 30 秒，要做的是**調高** `terminationGracePeriodSeconds`。

## Q7 ✅ 少了 `--mount-proc`

> 你的答案：會看到 host 上的process list, 因為沒有獨立掛載 proc。

正確。關鍵連結是：`ps` 的資料來自 `/proc`，而此時的 `/proc` 還是 host 的。

---

## 一定要記住的三句話

1. **137 = 被 SIGKILL**。是不是 OOM，看 `Reason` 和 `journalctl -k`。
2. **`*.max` 是設定，`cpu.stat` / `memory.events` 是證據。**
3. **刪 Pod 等滿 30 秒 = SIGTERM 沒被處理**，要修 app 或 ENTRYPOINT，不是改用 SIGKILL。

Q2、Q3、Q5、Q6 會在 Day 6 複測。

---

## References

1. journalctl(1) — `-k, --dmesg`（"Show only kernel messages... This implies --boot=0 unless explicitly specified otherwise"），https://man7.org/linux/man-pages/man1/journalctl.1.html
2. 本機實測 2026-12-27，`lab`（Ubuntu 24.04、kernel 6.8）：`journalctl -k`、同一個 network namespace 內啟動兩個 `http.server`、PID 1 分別為 shell 與 `exec` 後的 app 時送 SIGTERM
3. Kubernetes — Resource Management for Pods and Containers（memory limit 由 kernel OOM 執行；範例輸出 `Reason: OOMKilled`、`Exit Code: 137`），https://kubernetes.io/docs/concepts/configuration/manage-resources-containers/
4. Kubernetes — Termination of Pods > Pod Termination Flow、Forced Pod termination（"The resource may continue to run on the cluster indefinitely"），https://kubernetes.io/docs/concepts/workloads/pods/pod-termination/
5. Kubernetes — Pod Lifecycle > How Pods handle problems with containers（CrashLoopBackOff 成因包含 "Application errors that cause the container to exit"），https://kubernetes.io/docs/concepts/workloads/pods/pod-lifecycle/
6. Linux kernel — Control Group v2 > `cpu.stat`，https://docs.kernel.org/admin-guide/cgroup-v2.html
7. Docker Docs — Dockerfile reference > ENTRYPOINT（shell form 的程式不是 PID 1，"will not receive Unix signals"；啟動 script 應使用 `exec`），https://docs.docker.com/reference/dockerfile/#entrypoint
