# Day 2 — Container 底層原理：namespace、cgroup、OOM

日期：2026-12-23
路線圖：[[00-k8s-roadmap]] ｜ 對應 Day 1 錯題：C1、C3、A2（[[2026-12-21-day1-phase0-correction]]）

**今天的目標**：不用 Docker，只用 Linux 內建功能做出一個「陽春 container」，並親眼看到 kernel 把它殺掉。

> **Container ＝ 一般 Linux 程序 ＋ namespace（看得到什麼）＋ cgroup（能用多少）**

**做法**：每個實驗先寫下你的**預測**，再執行，最後才展開結果對照。所有指令都已在 `lab` 實測過 [9]。

進入 VM（開兩個終端機，稱為 **T1** 和 **T2**）：

```powershell
multipass shell lab
```

---

## 實驗 1：用 namespace 隔離「看得到什麼」

### 1-1 建立隔離環境

T1：

```bash
readlink /proc/self/ns/{pid,net,uts}     # 先記下 host 的 namespace 編號
sudo unshare --pid --fork --mount-proc --uts --net --ipc bash
```

現在你在新的 namespace 裡，依序執行：

```bash
hostname box
hostname
echo $$
ps aux
ip -br addr
readlink /proc/self/ns/{pid,net,uts}
cat /etc/hostname
```

**預測**：

1. `ps aux` 會看到幾個程序？你的 bash 的 PID 是多少？
2. `ip -br addr` 看得到 `eth0` 嗎？
3. 在 T2（host）執行 `hostname`，會是 `box` 還是 `lab`？
4. `cat /etc/hostname` 會是什麼？

你的預測：

> [!success]- 實測結果（先預測再展開）
>
> 1. 只有 bash 和 ps 兩個程序，bash 是 **PID 1**
> 2. 沒有 `eth0`，只有狀態為 DOWN 的 `lo` → `ping 1.1.1.1` 得到 `Network is unreachable`
> 3. T2 仍然是 `lab`：hostname 的修改只影響新的 UTS namespace
> 4. 仍然是 `lab`：`--mount-proc` 雖然建立了新的 mount namespace，但**檔案內容還是 host 的**。真正的 container 還會換掉根目錄，改用 image 的檔案系統，我們少做了這一步
> 5. `pid`、`net`、`uts` 的編號都和 host 不同；編號不同就是不同的 namespace

每個參數的作用：

| 參數                        | 作用                                                              |
| --------------------------- | ----------------------------------------------------------------- |
| `--pid`                     | 新的 PID namespace                                                |
| `--fork`                    | 先 fork 再執行程式，這個子程序才會是新 PID namespace 的 PID 1 [1] |
| `--mount-proc`              | 重新掛載 `/proc`，並自動建立新的 mount namespace [1]              |
| `--uts` / `--net` / `--ipc` | hostname / 網路 / IPC 隔離                                        |

**少了參數會怎樣**（實測）：

- 沒有 `--mount-proc`：`echo $$` 是 1，但 `ps aux` 還是列出 host 的一百多個程序，因為 `ps` 讀的是 `/proc`，而它還是 host 的。
- 沒有 `--fork`：bash 自己不在新的 PID namespace 裡，跑完第一個子程序後就出現 `fork: Cannot allocate memory`。原因是第一個子程序成為 PID 1，它一結束，這個 namespace 就不能再建立程序 [2]。**看到這個訊息不一定是記憶體不足。**

做完後輸入 `exit` 離開。

### 1-2 從 host 看，它只是一個普通程序

T1：

```bash
sudo unshare --pid --fork --mount-proc --net --uts sleep 300
```

T2：

```bash
P=$(pgrep -xn sleep)
grep NSpid /proc/$P/status
sudo lsns -p $P
```

**預測**：`NSpid` 會顯示幾個數字？代表什麼？

你的預測：

> [!success]- 實測結果
> `NSpid: 6649 1` → 同一個程序有**兩個 PID**：在 host 是 6649，在自己的 namespace 裡是 1。
> `lsns` 顯示它的 mnt、uts、pid、net 是新的，而 user、ipc、cgroup、time 仍和 host 的 `/sbin/init` 共用（因為沒有要求隔離它們）。
>
> **這就是 container 和 VM 的根本差異**：container 是 host 上看得到的程序，共用 host 的 kernel；VM 有自己的 kernel。

### 1-3 模擬 Pod：兩個程序共用 network namespace

保持 T1 的 `sleep 300` 執行，在 T2 接著做：

```bash
sudo nsenter -t $P -n ip link set lo up
sudo nsenter -t $P -n timeout 30 python3 -m http.server 8080 >/dev/null 2>&1 &
sleep 1
sudo nsenter -t $P -n curl -s -o /dev/null -w '%{http_code}\n' localhost:8080   # A：同一個 net namespace
curl -s -o /dev/null -w '%{http_code}\n' localhost:8080                          # B：host
```

**預測**：A 和 B 各會得到什麼？

你的預測：

> [!success]- 實測結果
> A 得到 `200`；B 得到 `000`（連不上，curl exit code 7）。同樣寫 `localhost`，但屬於不同的 network namespace，就是不同的網路。
>
> **對應 K8s**：同一個 Pod 裡的 container 共用 network namespace，包括 IP 和 port，所以可以用 `localhost` 互連 [3]。反過來說，同一個 Pod 裡的兩個 container **不能監聽同一個 port**。

做完後在 T1 按 Ctrl+C；如果停不掉，在 T2 執行 `sudo kill -9 $P`（實驗 3 會解釋為什麼停不掉）。

---

## 實驗 2：用 cgroup 限制「能用多少」

### 2-1 記憶體上限與 OOM

```bash
C=/sys/fs/cgroup/d2oom
sudo mkdir $C                          # 建立目錄就等於建立一個 cgroup
echo 100M | sudo tee $C/memory.max     # 相當於 limits.memory: 100Mi
cat $C/memory.max

cat > /tmp/eat.py <<'EOF'
b = []
for i in range(1, 31):
    b.append(bytearray(10 * 1024 * 1024))
    print(i * 10, "MB", flush=True)
EOF

sudo bash -c "echo \$\$ > $C/cgroup.procs; exec python3 /tmp/eat.py"
echo "exit=$?"
```

**預測**：

1. 程式最後會印到幾 MB？
2. exit code 是多少？為什麼？

你的預測：

找出兇手：

```bash
cat $C/memory.events
sudo dmesg | grep -iE 'oom|killed process' | tail -4
```

> [!success]- 實測結果
>
> 1. 印到 `90 MB` 就被殺掉。Python 直譯器本身也要用記憶體，所以還沒印出 100 就到上限了
> 2. `exit=137`，也就是 128 + 9（SIGKILL）[4]
> 3. `memory.events` 顯示 `oom_kill 1`
> 4. dmesg：
>    ```
>    oom-kill:constraint=CONSTRAINT_MEMCG,...,oom_memcg=/d2oom,...,task=python3
>    Memory cgroup out of memory: Killed process 6624 (python3) ... anon-rss:102016kB
>    ```
>
> **這台 VM 根本沒裝 Docker 和 containerd，程序還是被 OOM 殺了** → 直接證明動手的是 **kernel**，訂正 Day 1 的 C3。
> `CONSTRAINT_MEMCG` 表示是「這個 cgroup 到上限」，不是整台機器沒記憶體。

官方定義：cgroup 的用量達到 `memory.max` 而且無法再回收時，kernel 會在**這個 cgroup 裡**觸發 OOM killer [5]。

### 2-2 CPU 上限：不會被殺，只會變慢

```bash
C2=/sys/fs/cgroup/d2cpu
sudo mkdir $C2
echo "20000 100000" | sudo tee $C2/cpu.max    # 每 100000 µs 最多用 20000 µs
sudo bash -c "echo \$\$ > $C2/cgroup.procs; exec timeout 5 sh -c 'while :; do :; done'"
grep -E '^usage_usec|^nr_|^throttled' $C2/cpu.stat
```

**預測**：無窮迴圈跑了 5 秒，實際用到的 CPU 時間（`usage_usec`）大約是幾秒？

你的預測：

> [!success]- 實測結果
> `usage_usec 1019607` ≈ 1.02 秒，正好是 5 秒的 20%。
> `nr_periods 51`、`nr_throttled 51`：每個週期都被限速。程序沒有被 OOM 殺掉（它是被 `timeout` 正常結束的）。

|               | 超過 CPU limit          | 超過 memory limit     |
| ------------- | ----------------------- | --------------------- |
| kernel 的反應 | **throttle**（限速）[6] | **OOM kill** [6]      |
| 症狀          | 變慢、延遲變高          | exit 137、`OOMKilled` |
| 設定（上限）  | `cpu.max`               | `memory.max`          |
| 證據（有沒有撞到） | `cpu.stat` 的 `nr_throttled`、`throttled_usec` [5] | `memory.events` 的 `oom_kill` [5] |

為什麼不同：CPU 時間可以「等下一個週期再給」，但已經被佔用的記憶體沒辦法暫時收回。

清理（cgroup 裡沒有程序時才能刪除）：

```bash
sudo rmdir /sys/fs/cgroup/d2oom /sys/fs/cgroup/d2cpu; rm /tmp/eat.py
```

---

## 實驗 3：PID 1 不理會 SIGTERM

T1：

```bash
sudo unshare --pid --fork --mount-proc sleep 300
```

T2：

```bash
P=$(pgrep -xn sleep)
sudo kill -TERM $P; sleep 1; ps -p $P      # 還在嗎？
sudo kill -KILL $P; sleep 1; ps -p $P      # 還在嗎？
```

**預測**：一般的 `sleep` 收到 SIGTERM 會立刻結束，這個呢？

你的預測：

> [!success]- 實測結果
> SIGTERM 之後**還活著**；SIGKILL 才結束。
>
> 原因：PID namespace 的 PID 1 只會收到**它自己有註冊 handler** 的 signal；從上層 namespace 送來的 SIGKILL 和 SIGSTOP 則是例外，會強制生效 [2]。
> 對照組：同樣是 PID 1，但用 `trap` 處理 SIGTERM 的 bash，收到後有執行清理並正常結束。

**對應 K8s（把 A2 補完整）**：刪除 Pod 時，會先對每個 container 的 PID 1 送 SIGTERM，等 grace period（預設 30 秒）結束後再送 SIGKILL [7]。app 是 PID 1 又沒處理 SIGTERM 的話：

- 每次刪 Pod 或滾動更新，都要**白等 30 秒**
- 最後被強制終止，處理到一半的請求會中斷，exit code 也是 **137**

→ 所以 **137 不一定是 OOM**，它只代表「被 SIGKILL 殺掉」。要看 `kubectl describe pod` 的 `Reason` 是不是 `OOMKilled` [8]。

---

## 重點整理

1. namespace 管**看得到什麼**，cgroup 管**能用多少**；兩者都是 kernel 功能，Docker 和 containerd 只是幫你設定。
2. container 是 host 上的程序，共用 kernel；同一個程序在內外有不同的 PID。
3. 同一個 Pod 的 container 共用 network namespace → `localhost` 互通，port 會衝突。
4. memory 超過上限 → kernel OOM kill；CPU 超過上限 → throttle。
5. 137 = 128 + 9 = 被 SIGKILL 殺掉。OOM 是常見原因，但不是唯一原因。
6. PID 1 必須自己處理 SIGTERM，才能 graceful shutdown。

---

## 驗收題（不看上面，用自己的話回答）

> 訂正：[[2026-12-27-day2-correction]]（3✅ 3⚠️ 1❌）

1. 用一句話說明 container 是什麼，並說出它和 VM 最根本的差異。
   container 共用kernel，使用namespace管看得到，cgroup管能用多少，VM有自己獨立的kernel。

2. 同事說「Pod 被 OOMKilled，是 containerd 的 bug」。你會怎麼反駁？在 node 上用什麼指令找證據？
   kubectl describe pod 看原因，OOMKilled是kernel的行為。

3. Pod 的 exit code 是 137，列出兩種可能原因，並說明怎麼分辨。
   可能是OOM kill, 也可能是受到 kill signal, 可以看kubectl describe pod.

4. 一個 Pod 裡有 `web`（監聽 8080）和 `sidecar`（也想監聽 8080），會發生什麼事？為什麼？
   因為Pod共用network namespace 所以會有port collision.

5. 服務變得很慢，但沒有重啟，也沒有 OOMKilled。你懷疑是哪一種 limit？要看哪個 cgroup 檔案的哪個欄位?
   CPU throttle. cpu.max

6. 每次 `kubectl delete pod` 都要等大約 30 秒，最可能的原因是什麼？怎麼修？
   會先發送 signal terminate, 等 30秒後 ，才發signal kill。 直接發 signal kill

7. `unshare` 少了 `--mount-proc`，`ps aux` 會看到什麼？為什麼？
   會看到 host 上的process list, 因為沒有獨立掛載 proc。

---

## References

1. unshare(1) — `--fork`、`--mount-proc`，https://man7.org/linux/man-pages/man1/unshare.1.html
2. pid_namespaces(7) — The namespace init process，https://man7.org/linux/man-pages/man7/pid_namespaces.7.html
3. Kubernetes — Pods > Pod networking（"Every container in a Pod shares the network namespace, including the IP address and network ports"），https://kubernetes.io/docs/concepts/workloads/pods/
4. bash(1) — EXIT STATUS（"When a command terminates on a fatal signal N, bash uses the value of 128+N as the exit status"），https://man7.org/linux/man-pages/man1/bash.1.html
5. Linux kernel — Control Group v2 > `memory.max`、`cpu.max`，https://docs.kernel.org/admin-guide/cgroup-v2.html
6. Kubernetes — Resource Management for Pods and Containers（"cpu limits are enforced by CPU throttling"、"memory limits are enforced by the kernel with out of memory (OOM) kills"），https://kubernetes.io/docs/concepts/configuration/manage-resources-containers/
7. Kubernetes — Termination of Pods，https://kubernetes.io/docs/concepts/workloads/pods/pod-termination/ （沿用 Day 1 A2 的引用）
8. 同 [6]，範例輸出 `Reason: OOMKilled`、`Exit Code: 137`
9. 本機實測 2026-12-23：`lab`（Ubuntu 24.04.5、kernel 6.8.0-155-generic、cgroup v2、無 swap、未安裝 Docker/containerd）。PID 等數字每次執行都會不同

> 1–6 於 2026-12-23 讀取原文。
