# Day 3 — Node 維運：systemd、swap、磁碟、Bash

日期：2026-12-27
路線圖：[[00-k8s-roadmap]] ｜ 對應錯題：A1、A3、A4、E2（[[2026-12-21-day1-phase0-correction]]）、Q5、Q6（[[2026-12-27-day2-correction]]）

**今天的目標**：親手弄壞一個 service 再修好，最後寫出一支檢查 node 能不能裝 K8s 的 script。Phase 1 會直接用到它。

**今天的主線：設定 ≠ 證據**

| 主題 | 設定（我希望怎樣） | 證據（實際怎樣） |
|---|---|---|
| systemd | unit file、`is-enabled` | `is-active`、`journalctl -u` |
| swap | `/etc/fstab` | `swapon --show` |
| 磁碟 | — | `df`、`du`、`lsof` |
| Bash | 指令寫了什麼 | exit code |

**做法**：先把預測填在 `＿＿`，再執行，最後展開對照。**預測會跟驗收題一起訂正，猜錯沒關係，空白才可惜。**
全程在 VM 裡操作（`multipass shell lab`）。⚠️ **不要重開 `lab`**，IP 會變。指令都已在 `lab` 實測 [1]。

---

## 實驗 1：systemd —— 修好一個起不來的 service

kubelet 和 containerd 都是 systemd service。這裡用一個假的 `demo` 練習，流程和修 kubelet 相同。

### 1-1 建立一個壞掉的 service

```bash
sudo mkdir -p /opt/demo
sudo tee /opt/demo/app.sh >/dev/null <<'EOT'
#!/bin/bash
source /opt/demo/app.conf || { echo "FATAL: cannot load /opt/demo/app.conf" >&2; exit 1; }
echo "demo started, NAME=$NAME"
while true; do sleep 1; done
EOT

sudo tee /etc/systemd/system/demo.service >/dev/null <<'EOT'
[Unit]
Description=Demo service for K8s node practice

[Service]
ExecStart=/opt/demo/app.sh
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOT

sudo systemctl daemon-reload
sudo systemctl start demo
echo "exit=$?"
systemctl is-active demo
```

**預測**（這個 service 有兩個錯，現在一定跑不起來）：
1. `systemctl start` 的 exit code 是 0 還是非 0？ 0
2. `is-active` 會顯示什麼？ activating

> [!success]- 實測結果
> 1. **`exit=0`**。`start` 沒報錯，不代表程式有跑起來
> 2. `activating`：systemd 正在反覆重試（`Restart=always`）
>
> 每次重試的瞬間可能短暫顯示 `active`（實測遇過一次），所以只看一次 `is-active` 不夠，要再用 `status` 確認。

### 1-2 找出原因並修好

**先自己修，不要看下面。** 只用這兩個指令找線索，每修好一個錯就再看一次：
```bash
systemctl status demo --no-pager
journalctl -u demo --no-pager -n 10
```

> [!tip]- 提示
> 第一個錯看 `status` 裡的 `status=203/EXEC`；第二個錯看 log 裡 app 自己印的訊息。

> [!success]- 解答
> **錯誤 1：`status=203/EXEC`** → systemd 連程式都無法執行 [2]。這裡是忘了給執行權限：
> ```bash
> sudo chmod +x /opt/demo/app.sh
> ```
> **錯誤 2：`status=1/FAILURE`** → 程式有執行，但自己結束了。原因要看 log：
> ```
> app.sh: line 2: /opt/demo/app.conf: No such file or directory
> FATAL: cannot load /opt/demo/app.conf
> ```
> ```bash
> echo 'NAME=lab' | sudo tee /opt/demo/app.conf
> ```
> 約 3 秒後 systemd 自動重啟它，`is-active` 變成 `active`。

| 看到                        | 代表        | 往哪裡查                      |
| ------------------------- | --------- | ------------------------- |
| `203/EXEC`                | 程式無法執行    | 路徑、執行權限、第一行 `#!`          |
| `1/FAILURE` 等一般 exit code | 程式自己結束    | `journalctl -u` 裡 app 的訊息 |
| `9/KILL`                  | 被 SIGKILL | OOM，或停止逾時（1-4）            |

### 1-3 `start` 和 `enable` 是兩件事

```bash
systemctl is-active demo; systemctl is-enabled demo
sudo systemctl enable demo
systemctl is-enabled demo
```

- `start`：**現在**啟動。`enable`：**開機時**自動啟動，但不會現在啟動 [3]。兩個都要就用 `enable --now`。
- 改過 unit file 一定要 `sudo systemctl daemon-reload` [3]，否則 systemd 仍用舊設定。實測：把 `RestartSec` 從 3 改成 5 後直接 restart，`systemctl show demo -p RestartUSec` 還是 `3s`，reload 之後才變成 `5s`。

### 1-4 重考 Day 2 Q6：不理會 SIGTERM 的 service

```bash
sudo sed -i '2i trap "" TERM' /opt/demo/app.sh                                  # 讓 app 忽略 SIGTERM
sudo sed -i '/RestartSec/a TimeoutStopSec=5' /etc/systemd/system/demo.service
sudo systemctl daemon-reload
sudo systemctl restart demo; sleep 1
time sudo systemctl stop demo
journalctl -u demo --no-pager -n 5
```

**預測**：
1. `stop` 會花幾秒？ 5
2. 最後是哪個 signal 結束它的？ SIGKILL

> [!success]- 實測結果
> 1. `real 0m5.101s`，等滿 `TimeoutStopSec`
> 2. SIGKILL：`Killing process ... with signal SIGKILL`、`status=9/KILL`、`Failed with result 'timeout'`
>
> 這和刪 Pod 等滿 30 秒是**同一個機制**：先送 SIGTERM，逾時再送 SIGKILL [4]。
>
> | systemd | Kubernetes |
> |---|---|
> | `TimeoutStopSec` | `terminationGracePeriodSeconds` |
>
> 要修的一樣是 app：讓它處理 SIGTERM。

清理：
```bash
sudo systemctl disable demo
sudo rm -r /opt/demo /etc/systemd/system/demo.service
sudo systemctl daemon-reload
```

> **預告 Phase 1**：裝好 kubelet、還沒跑 `kubeadm init` 之前，kubelet **每幾秒重啟一次是正常的**，它在等 kubeadm 給設定 [5]。不要急著修。

---

## 實驗 2：swap —— 關掉，而且重開機後還是關的

kubelet 預設偵測到 swap 就啟動失敗 [5]。`lab` 本來沒有 swap，先造一個：

```bash
sudo cp /etc/fstab /root/fstab.bak          # 改系統設定檔前先備份
sudo fallocate -l 256M /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile
printf '/swapfile\tnone\tswap\tsw\t0\t0\n' | sudo tee -a /etc/fstab
swapon --show
```

現在關掉，再用 `swapon -a` **模擬重開機**（它會啟用 fstab 裡所有的 swap [6]）：
```bash
sudo swapoff -a
swapon --show              # A
sudo swapon -a
swapon --show              # B
```

**預測**：
1. A 和 B 各會看到什麼？ A 沒有顯示任何結果，B顯示 /swapfile 256M

> [!success]- 實測結果
> A 是空的；B 的 `/swapfile` **又回來了**。`swapoff -a` 只改變現在的狀態，沒有動到 fstab 這個設定。

讓它永久關閉。Day 1 筆記原本給的是第一種寫法：
```bash
sudo sed -i '/ swap / s/^/#/' /etc/fstab;             tail -1 /etc/fstab   # 寫法 1
sudo sed -i '/^[^#].*\sswap\s/ s/^/#/' /etc/fstab;    tail -1 /etc/fstab   # 寫法 2
```

**預測**：
2. 哪一個寫法有效？為什麼？ 寫法2，找非#開頭那一行，\sswap\s找到任何空白分隔。

> [!success]- 實測結果
> **寫法 1 完全沒作用，也沒有任何錯誤訊息。** 它找的是「空白 swap 空白」，但這一行用 **tab** 分隔，而 fstab 的欄位可以用 tab 或空白分隔 [7]。
> 寫法 2 的 `\s` 兩種都符合，`^[^#]` 則避免重複註解。
>
> **教訓：指令沒報錯，不代表有生效。改完設定一定要看證據。**（Day 1 筆記是我寫錯，已更正。）

驗證並還原：
```bash
sudo swapoff -a; sudo swapon -a; swapon --show    # 模擬重開機後仍然是空的，才算成功
sudo rm /swapfile
sudo cp /root/fstab.bak /etc/fstab && sudo rm /root/fstab.bak
```

---

## 實驗 3：磁碟滿了，`df` 和 `du` 卻對不上

用一個 200M 的小磁碟練習，不會影響 VM 本身：
```bash
sudo fallocate -l 200M /var/tmp/d3.img
sudo mkfs.ext4 -q /var/tmp/d3.img
sudo mkdir /mnt/d3 && sudo mount -o loop /var/tmp/d3.img /mnt/d3
sudo chown $USER /mnt/d3
mkdir -p /mnt/d3/log/app /mnt/d3/images
dd if=/dev/zero of=/mnt/d3/images/a.bin bs=1M count=20 status=none

# 一個瘋狂寫 log 的 app，在背景執行
python3 -c "
import time
f = open('/mnt/d3/log/app/app.log', 'wb')
try:
    while True: f.write(b'x' * 1048576); f.flush()
except OSError as e: print('app:', e, flush=True)
time.sleep(600)" &
```
看到 `app: [Errno 28] No space left on device` 後，照 A4 的兩步驟查，然後刪掉大檔案：
```bash
df -h /mnt/d3                                    # 1. 哪個檔案系統滿了
sudo du -xh --max-depth=2 /mnt/d3 | sort -h      # 2. 哪個目錄最大
rm /mnt/d3/log/app/app.log
df -h /mnt/d3
sudo du -xsh /mnt/d3
```

**預測**：
1. 刪掉後，`df` 的使用率會降下來嗎？ 會

> [!success]- 實測結果
> **不會。** `df` 仍是 158M、100%，`du` 卻只有 21M。
>
> 原因：app 還開著這個檔案。檔名雖然刪了，但只要還有程序開著它，空間就不會釋放 [8]。`du` 從目錄加總，看不到沒有檔名的檔案；`df` 問的是檔案系統實際用量。

找出是誰占著：
```bash
sudo lsof +aL1 /mnt/d3        # 這個檔案系統上「已刪除但還開著」的檔案 [9]
```
```
COMMAND  PID   USER   FD  TYPE ... NAME
python3  9868  ubuntu 3w  REG  ... /mnt/d3/log/app/app.log (deleted)
```
讓那個程序結束，空間才會回來（把 `<PID>` 換成你看到的數字）：
```bash
kill <PID>; sleep 1; df -h /mnt/d3
```
⚠️ 不要寫成 `lsof +L1 /mnt/d3`。少了 `a` 會列出整台機器的結果，實測就混進一個無關的系統程序，照著 kill 會殺錯。

清理：
```bash
sudo umount /mnt/d3 && sudo rmdir /mnt/d3 && sudo rm /var/tmp/d3.img
```

**對應 K8s**：磁碟可用空間太低時，kubelet 會回報 **DiskPressure**，先清掉停止的 container 和沒用到的 image，不夠再驅逐 Pod。預設門檻是 `nodefs.available < 10%`、`imagefs.available < 15%` [10]。

> **選做**：不能停掉 app 時，可以用 `truncate -s 0 app.log` 清空內容，不要用 `rm`。實測空間會立刻釋放（app 要用附加模式寫檔）。

---

## 實驗 4：Bash —— 寫出你的 node 檢查 script

### 4-1 五個基本元素

一段一段貼進 VM 執行，看輸出：
```bash
# (1) 變數：等號兩邊不能有空格
n=lab
echo "$n"        # lab    雙引號會代入變數
echo '$n'        # $n     單引號原樣輸出

# (2) exit code：0 是成功，非 0 是失敗 [11]
ls /nope; echo $?                  # 2
[ "$(nproc)" -ge 2 ]; echo $?      # 0    $(...) 取得指令的輸出

# (3) if：看的就是 exit code
if systemctl is-active --quiet ssh; then echo up; else echo down; fi

# (4) for 迴圈
for n in cp1 w1 w2; do
  echo "node=$n"
done

# (5) 函式：$1 是第一個參數
greet() { echo "hi $1"; }
greet lab
```

`[ ... ]` 常用的判斷：

| 寫法 | 意思 |
|---|---|
| `[ "$a" -ge 2 ]`、`-lt`、`-eq` | **數字** ≥、<、= |
| `[ "$a" = "x" ]` | **字串**相等 |
| `[ -z "$a" ]` | 字串是空的 |

`[` 後面和 `]` 前面**一定要有空格**。

**預測**：
```bash
f="a b"
for x in $f;   do echo "[$x]"; done      # A
for x in "$f"; do echo "[$x]"; done      # B
```
1. A 和 B 各印出幾行？ A 2行；B 1行

> [!success]- 實測結果
> A 印 2 行（`[a]`、`[b]`），B 印 1 行（`[a b]`）。沒加引號時，值會在空白處被拆開。**預設都加雙引號**；只有刻意要把一串清單拆成多個項目時才不加，例如 `for n in $nodes`。

### 4-2 自己寫 `node-check.sh`

在 VM 裡執行 `nano ~/node-check.sh`（存檔 Ctrl+O、Enter，離開 Ctrl+X），貼上骨架，完成 5 個 `TODO`：

```bash
#!/usr/bin/env bash
set -u                       # 用到沒定義的變數就報錯

fail=0

# 用法：check "名稱" 指令 [參數...]
check() {
  local name="$1"
  shift                      # 拿掉第一個參數，剩下的就是要執行的指令
  if "$@"; then
    echo "[PASS] $name"
  else
    echo "[FAIL] $name"
    fail=$((fail + 1))
  fi
}

# 範例
cpu_ok()     { [ "$(nproc)" -ge 2 ]; }
mem_ok()     { [ "$(free -m | awk '/^Mem:/ {print $2}')" -ge 1700 ]; }
port_free()  { [ -z "$(ss -Hltn "sport = :$1")" ]; }

# TODO 1：swap 關閉時成功（提示：swapon --show 的輸出是空的）
swap_off()   { false; }

# TODO 2：ip_forward 是 1 時成功（提示：sysctl -n net.ipv4.ip_forward）
forward_on() { false; }

# TODO 3：根目錄使用率小於 85 時成功
#   提示：df --output=pcent / | tail -1 | tr -dc '0-9'  會印出純數字
disk_ok()    { false; }

echo "== node: $(hostname) =="
check "cpu >= 2" cpu_ok
check "memory >= 1700M" mem_ok
check "swap off" swap_off
check "disk / < 85%" disk_ok
check "ip_forward = 1" forward_on

# TODO 4：用 for 迴圈檢查 port 6443 和 10250 沒被占用

echo "failed: $fail"
# TODO 5：fail 是 0 時，script 的 exit code 要是 0；否則非 0
```

執行：
```bash
bash -n ~/node-check.sh          # 只檢查語法
bash ~/node-check.sh; echo "exit=$?"
```

每項檢查的依據：CPU ≥ 2、RAM 2 GB [5]（kubeadm 程式實際檢查的下限是 **1700 MB** [12]，所以 2G 的 VM 顯示 1902 也能過）、swap [5]、`ip_forward` [13]、6443 是 API server、10250 是 kubelet [14]。磁碟 85% 對應 imagefs 的驅逐門檻 [10]。

**寫好後要通過這 3 個測試**（測試 script 會不會抓到問題，比看到全部 PASS 更重要）：

| 測試                                                  | 預期                                              |
| --------------------------------------------------- | ----------------------------------------------- |
| 直接執行                                                | 只有 `ip_forward = 1` 是 FAIL，`failed: 1`，`exit=1` |
| 先執行 `python3 -m http.server 6443 >/dev/null 2>&1 &` | `port 6443 free` 變成 FAIL（測完用 `kill %1` 關掉，只在同一個終端機有效；其他終端機用 `pgrep -ax python3` 找 PID）      |
| 先照實驗 2 建立並開啟 swap（不用改 fstab）                        | `swap off` 變成 FAIL（測完 `swapoff` 並刪除）            |
| 只占用 **16443**（不占用 6443） | `port 6443 free` 仍然是 PASS，確認不會誤判 |

`ip_forward` 現在 FAIL 是**正確的**，Phase 1 才會打開，今天不用修。

> [!success]- 參考解答（先自己寫完，通過測試再看）
> ```bash
> swap_off()   { [ -z "$(swapon --show)" ]; }
> forward_on() { [ "$(sysctl -n net.ipv4.ip_forward)" = "1" ]; }
> disk_ok()    { [ "$(df --output=pcent / | tail -1 | tr -dc '0-9')" -lt 85 ]; }
>
> for p in 6443 10250; do
>   check "port $p free" port_free "$p"
> done
>
> echo "failed: $fail"
> [ "$fail" -eq 0 ]        # script 的 exit code 就是最後一個指令的 exit code
> ```

### 4-3 一次對多台 node 執行

現在只有 `lab`，Phase 1 把清單改成 `'cp1','w1','w2'` 就好。在 **Windows PowerShell**：
```powershell
multipass transfer lab:/home/ubuntu/node-check.sh .
foreach ($n in 'lab') {
  multipass transfer node-check.sh "${n}:/home/ubuntu/node-check.sh"
  multipass exec $n -- bash /home/ubuntu/node-check.sh
}
```

第一行可能印出 `cannot set permissions for local file`，實測檔案仍會完整傳回，可以忽略。

⚠️ **Windows 換行的坑**：在 Windows 上編輯 `.sh`，如果存成 CRLF，到 Linux 會出現 `$'\r': command not found` 或 `‘bash\r’: No such file or directory`。VS Code 右下角把 `CRLF` 切成 `LF` 再存檔。

---

## 重點整理

1. 服務排錯：`systemctl status` 看狀態和 exit code → `journalctl -u <服務>` 看原因。
2. `start` 是現在，`enable` 是開機時；改 unit file 要 `daemon-reload`。
3. 改變現況和改變設定是兩件事：`swapoff -a` 加上修改 fstab，才算真的關掉。
4. `df` 滿但 `du` 不大 → 有程序開著已刪除的檔案 → `lsof +aL1 <掛載點>`。
5. exit code 0 是成功；`if` 看的就是 exit code。變數預設加雙引號（要拆開清單時例外），`=` 兩邊不留空格。
6. **沒有錯誤訊息不等於成功**：每次改完都要看證據。

---

## 驗收題（不看上面；每一小題都要回答）

> 訂正：[[2026-12-28-day3-correction]]（11✅ 9⚠️ 2❌）

1. node 變成 `NotReady`，你懷疑是 kubelet。
   (a) 用哪個指令看它的狀態？ systemctl status kubelet
   (b) 用哪個指令看它的 log？ journalctl -u kubelet
   (c) 看到 `status=203/EXEC` 和 `status=1/FAILURE`，下一步各往哪裡查？ 203/EXEC => 檔案不能執行；status=1/FAILURE => 檔案未存在

2. 你手動啟動 containerd，一切正常。隔天 VM 重開，containerd 沒起來。
   (a) 原因是什麼？systemd 沒有 --enable
   (b) 用哪個指令確認？ systemctl status containerd
   (c) 用哪個指令修？systemctl  enable containerd

3. 你執行了 `swapoff -a`，kubelet 正常了。重開機後又壞了。
   (a) 為什麼？ 因為 fstab 自動掛載swap
   (b) 要改哪個檔案？/etc/fstab
   (c) 不重開機，怎麼證明你改對了？swapon -a，swapon --show 看有沒有結果

4. `df -h` 顯示 100%，但 `du` 加總只有 20%。
   (a) 最可能的原因是什麼？空間被某個程序占用
   (b) 用哪個指令找出兇手？lsof +a1L 占用最多的檔案
   (c) 怎麼把空間要回來？找出占用程序，並停止；或是 cat /dev/null > 某個檔案

5. `systemctl stop myapp` 每次都要等 90 秒，最後 log 出現 `status=9/KILL`。
   (a) 原因是什麼？SIGTERM 等timeout 90秒，發SIGKILL
   (b) 該怎麼修？myapp handle sigterm 
   (c) 同樣的 app 放到 K8s 上，刪 Pod 時會看到什麼現象？會發生不斷重啟。

6. 下面這段有 3 個錯。(a) 寫出正確版本。(b) 正確版本會印出幾行？ 3行
   ```bash
   nodes="cp1 w1 w2"
   for n in $nodes; then
     echo "$n"
   done
   ```

7. 貼上你寫的 `node-check.sh`，以及直接執行的輸出（包含 `exit=`）。
```bash
# TODO 1：swap 關閉時成功（提示：swapon --show 的輸出是空的）
swap_off()   { [ -z "$(swapon --show)" ]; }

# TODO 2：ip_forward 是 1 時成功（提示：sysctl -n net.ipv4.ip_forward）
forward_on() { [ "$(sysctl -n net.ipv4.ip_forward)" -eq 1 ]; }

# TODO 3：根目錄使用率小於 85 時成功
#   提示：df --output=pcent / | tail -1 | tr -dc '0-9'  會印出純數字
disk_ok()    { [ "$(df --output=pcent / | tail -1 | tr -dc '0-9')" -lt 85 ]; }

echo "== node: $(hostname) =="
check "cpu >= 2" cpu_ok
check "memory >= 1700M" mem_ok
check "swap off" swap_off
check "disk / < 85%" disk_ok
check "ip_forward = 1" forward_on

# TODO 4：用 for 迴圈檢查 port 6443 和 10250 沒被占用

ports="6443 10250"
for p in $ports;
do
  check "port $p free" port_free $p
done

echo "failed: $fail"
# TODO 5：fail 是 0 時，script 的 exit code 要是 0；否則非 0
[ "$fail" -eq 0 ]
```
---

## References

1. 本機實測 2026-12-27：`lab`（Ubuntu 24.04、kernel 6.8、2C/2G）。PID 和時間每次都會不同
2. systemd.exec(5) — Process Exit Codes（203 `EXIT_EXEC`："The actual process execution failed"），https://man7.org/linux/man-pages/man5/systemd.exec.5.html
3. systemctl(1) — `enable`（"does not have the effect of also starting any of the units being enabled"）、`daemon-reload`，https://man7.org/linux/man-pages/man1/systemctl.1.html
4. systemd.kill(5) — `KillSignal=`（預設 SIGTERM，"usually followed by SIGKILL"），https://man7.org/linux/man-pages/man5/systemd.kill.5.html ；systemd.service(5) — `TimeoutStopSec=`，https://man7.org/linux/man-pages/man5/systemd.service.5.html ；K8s 對應流程見 [[2026-12-27-day2-correction]] [4]
5. Kubernetes — Installing kubeadm（v1.38；2 GB RAM、2 CPUs、swap、"The kubelet is now restarting every few seconds, as it waits in a crashloop for kubeadm"），https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/install-kubeadm/
6. swapon(8) — `-a, --all`，https://man7.org/linux/man-pages/man8/swapon.8.html
7. fstab(5)（欄位 "separated by tabs or spaces"），https://man7.org/linux/man-pages/man5/fstab.5.html
8. unlink(2)（"the file will remain in existence until the last file descriptor referring to it is closed"），https://man7.org/linux/man-pages/man2/unlink.2.html
9. lsof(8) — `+L`（"+aL1 <file_system>" 選出該檔案系統上已 unlink 但仍開啟的檔案），https://man7.org/linux/man-pages/man8/lsof.8.html
10. Kubernetes — Node-pressure Eviction（Hard eviction thresholds、Node conditions、Reclaiming node level resources），https://kubernetes.io/docs/concepts/scheduling-eviction/node-pressure-eviction/
11. GNU Bash Manual — Exit Status，https://www.gnu.org/software/bash/manual/html_node/Exit-Status.html
12. kubeadm 原始碼 release-1.38 `constants.go`（`ControlPlaneNumCPU = 2`、`ControlPlaneMem = 1700`），https://github.com/kubernetes/kubernetes/blob/release-1.38/cmd/kubeadm/app/constants/constants.go
13. Kubernetes — Container Runtimes（`net.ipv4.ip_forward = 1`），https://kubernetes.io/docs/setup/production-environment/container-runtimes/
14. Kubernetes — Ports and Protocols，https://kubernetes.io/docs/reference/networking/ports-and-protocols/
