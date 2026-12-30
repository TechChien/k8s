# Phase 0 補考：訂正

日期：2026-12-30
題目與作答：[[2026-12-30-phase0-retest-correction]]（最後一節） ｜ 路線圖：[[00-k8s-roadmap]]

判定標記：✅ 正確　⚠️ 方向對，但不完整或有錯　❌ 錯誤或不會

---

## 總覽：15 小題，8✅ 5⚠️ 2❌ → **未通過**

| 通過條件 | 結果 |
|---|---|
| ✅ 達到 12 題 | ❌ 8 題 |
| ★ 題沒有 ❌ | ❌ Q3 |

| 題 | (a) | (b) | (c) | 差在哪裡 |
|---|---|---|---|---|
| 1. `1/FAILURE`、`203/EXEC` | ⚠️ | ✅ | — | 沒回答「怎麼知道」 |
| 2. 磁碟 | ✅ | ⚠️ | ⚠️ | `lsof` 又接檔案；不知道原因 |
| 3. ★ 改 script | ❌ | — | — | 只改了一個錯，也沒貼輸出 |
| 4. `dig cache` | ✅ | — | — | |
| 5. 兩個 137 | ⚠️ | ❌ | — | B 不是 kernel 送的；`Reason` 在 `Last State` |
| 6. ★ 一直 exit 0 | ⚠️ | — | — | 狀態是 `CrashLoopBackOff` |
| 7. `eth0` 位址 | ✅ | — | — | |
| 8. `sysctl -w` | ✅ | ✅ | — | |
| 9. ★ etcd 7 台 | ✅ | — | — | |
| 10. 重跑 script | ✅ | — | — | |

### 觀察到的模式

1. **有執行並貼輸出的 6 小題全對**（Q1b、Q2a、Q4、Q7、Q8a、Q8b）。唯一標了 🖥 卻沒貼輸出的 Q3，就是 ❌。
2. **上次的 6 個弱點補起來了**：`journalctl -u`、`dig` 不套用 `search`、`ip addr show`、`sysctl` 重新讀值、quorum 公式、冪等的理由。
3. **剩下三個觀念**，下面各有一個可以親眼看到結果的實驗：
   - `rm` 只刪檔名（Q2）
   - 137 是誰送的（Q5）
   - container 自己結束會怎樣（Q6）

---

## Q1 (a) ⚠️

> 你的答案：kubectl 有跑起來，containerd 沒有

選對了（應該是 **kubelet**；`kubectl` 是你打指令用的工具，不是 service）。但漏了「你怎麼知道」：
- `1/FAILURE`：1 是**程式自己**回傳的 exit code，所以它一定執行過。
- `203/EXEC`：**systemd** 執行檔案失敗，程式一行都沒跑 [1]。

(b) ✅ 更短的寫法：`journalctl -u ssh -n 20`。

## Q2 磁碟

(a) ✅ 第一行 `/usr` 是總計，不是底下的目錄。要 5 個就用 `head -n 6`。

**(b) ⚠️** 原因對。指令和上次是同一個錯：
> 你的答案：sudo lsof +aL1 /var/log/app.log

檔名已經被刪掉，`lsof` 找不到它。實測 [2]：

| 指令 | 結果 |
|---|---|
| `lsof +aL1 /var/log/zz-app.log` | `status error ... No such file or directory` |
| `lsof +aL1 /` | ✅ `sleep 32671 ... /var/log/zz-app.log (deleted)` |

不知道掛載點是哪個，就先問：`findmnt -T /var/log`。`lab` 的答案是 `/`。

**(c) ⚠️** 「每次都會」對。原因是**檔名和檔案內容是兩件事**：

| 動作 | 檔名 | 內容（占空間） |
|---|---|---|
| 一開始 | 在 | 在 |
| `rm` | **刪掉** | 還在，因為程序開著它 |
| 程序關閉檔案或結束 | — | **這時才釋放** [3] |

- `du` 是**照檔名**一個一個加，檔名沒了就算不到。
- `df` 問的是**檔案系統用了多少**，內容還在就算進去。

這是固定的規則，不是看運氣，所以每次都會。

## Q3 ★ ❌

`then` → `do` 改對了。第二個錯 `2&>1` 還在。實測你的版本 [2]：

| 版本 | `127.0.0.2`（通） | `192.0.2.1`（不通） |
|---|---|---|
| 你的 | `rc=1` ← **應該是 0** | `rc=1` |
| 改成 `2>&1` | `rc=0` ✅ | `rc=1` ✅ |

題目要求測兩次。第一次就會看到 `rc=1`，和「全部通過時 exit 0」不符。

**`bash -n` 抓不到這個錯**（實測 `rc=0` [2]），因為 `2&>1` 語法合法，只是意思不同。上次我寫「寫完先跑 `bash -n`」，只能抓語法錯，**一定還要實際執行**。

記法：`2>&1` 念成「2 **導向到** 1 那裡」，所以 `>` 緊跟在 `2` 後面，`&1` 是一組，表示「1 號輸出」。寫成 `&>1` 就變成寫進名叫 `1` 的檔案 [4]。你的目錄裡如果多了一個叫 `1` 的檔案，就是這樣來的。

## Q5 兩個 137

**(a) ⚠️**
> 你的答案：都是kernel，一個OOM，一個原因需要查

A ✅。B 的線索在題目裡：「**正在被刪除**」。
- 刪除 Pod：先送 SIGTERM，等 grace period，還沒結束就由 **container runtime** 送 SIGKILL [5]。
- 所以 B 真正的問題是**程式沒有處理 SIGTERM**。`journalctl -k` 查不到它。

用 Docker 做出兩種 137，實測 [2]：

| | A：超過記憶體 | B：`docker stop` |
|---|---|---|
| exit code | 137 | 137 |
| `OOMKilled` | `true` | `false` |
| `docker events` | `oom` → `die` | `kill sig=15` → `kill sig=9` |
| `journalctl -k` | `Killed process 32743 (python)` | **沒有紀錄** |

**(b) ❌**
> 你的答案：Status

在 **`Last State`** 底下（container 還沒被重啟時，在 `State` 底下）。官方範例 [6]：
```
State:          Running
Last State:     Terminated
  Reason:       OOMKilled      ← 這裡
  Exit Code:    137
```
記法：現在的 container 是 `State`，**上一個死掉的**是 `Last State`。要查死因，就看上一個。`Status` 是整個 Pod 的狀態。

## Q6 ★ ⚠️

> 你的答案：3 個，Starting，不會算，名稱不會變

「3 個」和「名稱不會變」✅，這是上次 Q13(c) 錯的地方，**核心觀念已經懂了**。還差兩個：

- **狀態**：大部分時間是 `CrashLoopBackOff`，意思是「正在等下一次重啟」[7]。剛結束的瞬間可能看到 `Completed`。kubectl 沒有 `Starting` 這個狀態。
- **`RESTARTS` 大約 5**。第一次馬上重啟，之後等 10、20、40、80、160 秒 [7]，累加起來：

| 第幾次重啟 | 1 | 2 | 3 | 4 | 5 | 6 |
|---|---|---|---|---|---|---|
| 大約在第幾秒 | 0 | 10 | 30 | 70 | 150 | 310（超過 5 分鐘） |

（依官方規則推算，叢集還沒建，未實測。）

exit 0 也會重啟，因為 `restartPolicy` 預設是 `Always` [7]。只想跑一次的程式，要用 **Job**（Phase 2）。

---

## 三個實驗（在 `lab` 做，約 15 分鐘）

先寫預測，再執行。

**實驗 1：`rm` 之後空間去哪了**
```bash
mkdir -p ~/m && sudo mount -t tmpfs -o size=100m tmpfs ~/m && sudo chmod 777 ~/m
(exec 3>~/m/app.log; head -c 50M /dev/zero >&3; exec sleep 300) &
sleep 1; df -h ~/m; du -sh ~/m         # 兩個都約 50M
rm ~/m/app.log
df -h ~/m; du -sh ~/m                  # 預測：df ＿＿  du ＿＿
sudo lsof +aL1 ~/m                     # 找到 PID
kill <PID>; df -h ~/m                  # 預測：＿＿
sudo umount ~/m
```

**實驗 2：兩種 137**
```bash
sudo docker run -d --name a --memory 50m --memory-swap 50m python:3.12-slim python -c 'x=bytearray(200*1024*1024)'
sudo docker run -d --name b python:3.12-slim sleep 600
sudo docker stop -t 5 b
sudo docker inspect -f '{{.Name}} {{.State.ExitCode}} OOMKilled={{.State.OOMKilled}}' a b    # 預測：a ＿＿  b ＿＿
sudo journalctl -k --since "2 min ago" | grep -i 'killed process'                            # 預測：幾行 ＿＿
sudo docker rm a b
```

**實驗 3：正常結束也會一直重啟**
```bash
sudo docker run -d --name c --restart always python:3.12-slim echo done
sleep 20; sudo docker ps -a --filter name=c
sudo docker inspect -f 'RestartCount={{.RestartCount}}' c      # 預測：＿＿  ID 和名字會變嗎 ＿＿
sudo docker rm -f c
```
實測 20 秒內重啟了 7 次，container ID 不變 [2]。Docker 的等待時間比 K8s 短，次數不能直接套用。

---

## 第二次補考（只剩 7 小題）

**規則**：做完實驗再寫，不看上面。🖥 要貼輸出，沒貼最多算 ⚠️。
**通過標準**：✅ 達到 **6 題**，而且 ★ 沒有 ❌。通過就進 Phase 1。

1. `systemctl status myapp` 顯示 `status=203/EXEC`。這時看 `journalctl -u myapp`，會不會有 myapp 自己印的錯誤訊息？為什麼？
2. `/data` 是獨立掛載的磁碟。`/data/db/big.log` 被 `rm` 了，但 `df` 還是 98%。
   (a) 寫出找到程序的指令。
   (b) 為什麼 `du /data` 看不到這個檔案，`df` 卻算進去？
3. ★ 🖥 寫一支 script：檢查 `ssh` 和 `cron` 兩個 service 是不是都在執行（用 `systemctl is-active`），**畫面上不能有任何輸出**（包括錯誤），全部在執行時 exit 0，否則 exit 1。執行兩次並貼上 exit code：一次照原樣，一次把 `cron` 換成 `nosuch`。
4. 一個 Pod 每次刪除都要等 30 秒，最後 exit code 是 137。
   (a) SIGKILL 是誰送的？node 上的 `journalctl -k` 會有紀錄嗎？
   (b) 另一個 Pod 半夜自己重啟過一次，現在是 `Running`。要看 `kubectl describe pod` 的哪一段、哪個欄位，才知道上次的死因？
5. ★ Deployment 有 2 個 Pod，程式啟動後立刻 exit 1。大約 1 分鐘後執行 `kubectl get pods`：幾個 Pod？`STATUS` 最可能是什麼？`RESTARTS` 大約多少？寫出算法。

---

## References

1. systemd.exec(5) — Process Exit Codes，https://man7.org/linux/man-pages/man5/systemd.exec.5.html
2. 本機實測 2026-12-30，`lab`（Ubuntu 24.04、Docker 29.1.3、`python:3.12-slim`）：作答的 script 與修正版各跑兩種 IP；開著 `/var/log/zz-app.log` 時刪除它再執行 `lsof`；`--memory 50m` 觸發 OOM；`docker stop -t 5`；`--restart always`。測試用的檔案和 container 都已清除
3. unlink(2)（"the file will remain in existence until the last file descriptor referring to it is closed"），https://man7.org/linux/man-pages/man2/unlink.2.html ；lsof(8)，https://man7.org/linux/man-pages/man8/lsof.8.html
4. GNU Bash Manual — Redirections，https://www.gnu.org/software/bash/manual/html_node/Redirections.html
5. Kubernetes — Termination of Pods（"The container runtime sends SIGKILL to any processes still running in any container in the Pod."），https://kubernetes.io/docs/concepts/workloads/pods/pod-termination/
6. Kubernetes — Resource Management for Pods and Containers（`Last State: Terminated`、`Reason: OOMKilled`、`Exit Code: 137`），https://kubernetes.io/docs/concepts/configuration/manage-resources-containers/
7. Kubernetes — Pod Lifecycle（"Kubernetes attempts an immediate restart based on the Pod restartPolicy"；"exponential backoff delay (10s, 20s, 40s, …), that is capped at 300 seconds"；"The default value is Always."），https://kubernetes.io/docs/concepts/workloads/pods/pod-lifecycle/
