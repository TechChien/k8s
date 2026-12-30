# Phase 0 複測卷

日期：2026-12-29
路線圖：[[00-k8s-roadmap]] ｜ 前置：先完成 [[2026-12-29-day6-dockerfile]] 的實驗

**範圍**：Day 1～5 所有 ⚠️ / ❌ 的觀念，全部換成新情境。

**規則**：

1. **不看筆記**。目標 60 分鐘，超過也沒關係，記下實際時間。
2. 每一小題都要回答。不會就寫「不知道」，猜的就標「猜」。
3. 交卷前，數一次有沒有漏掉小題（共 **35** 小題）。
4. 指令可以在 `lab` 執行確認。**有執行過的，在答案後面標「已執行」**。

**通過標準**：✅ 達到 **28 題（80%）**，而且標 ★ 的 5 題全部不是 ❌。通過就進 Phase 1；沒通過，只補錯的題目，不重來。

---

## A. Linux 與 Bash

1. `systemctl status containerd` 顯示 `Active: failed`、`status=1/FAILURE`。
   (a) `1/FAILURE` 告訴你什麼？程序啟動失敗
   (b) 寫出看原因的指令。journalctl -k

2. 你在一台新 node 安裝了 containerd，它現在是停止的，也沒有設定開機啟動。寫**一行**指令同時解決這兩件事。
   systemctl enable --now containerd

3. `/var` 使用率 95%。
   (a) 寫出找最大目錄的指令。 du -sh --max-depth=2 /var
   (b) `du` 加總只有 30%。原因是什麼？寫出確認的指令。可能是程序未結束，lsof +aL1 file
   (c) 某個程序正在寫入一個很大的 log。為什麼不該直接 `rm`？應該怎麼做？ 直接rm可能造成競態，導致資源無法釋放(猜)；cat /dev/null > log

4. ★ 這支 script 放在 `kubeadm join` 前面做檢查：
   ```bash
   ok=0
   for h in cp1 w1
     ping -c1 -W1 $h >/dev/null && ok=$((ok+1))
   done
   if [ "$ok" -eq 2 ]; then echo "all reachable"; fi
   ```
   (a) 找出語法錯誤並改正。
   將 ping 那行改成 if ping -c1 -W1 $h >/dev/null 2&>1; then
                           ok=$((ok+1))
   fi
   (b) 語法修好後，`w1` 連不到時，exit code 是多少？會造成什麼問題？ exit code 0, 以為沒錯誤都連得上。
   (c) 寫出修正。將最後一行改成 `[ "$ok" -eq 2 ]`

## B. 網路

5. (a) 封包從 Pod 連到外網，經過 node 時改寫哪個位址？叫什麼 NAT？ Source ip, SNAT
   (b) 封包從 Pod 連到 ClusterIP，改寫哪個位址？叫什麼 NAT？ Destination ip, DNAT

6. ★ Service 有 **4 個**後端，用 `statistic --probability` 平均分配。四條規則各寫多少？寫出算式。
   b1 -> 1/4
   b2 -> 3/4 _ 1/3
   b3 -> 2/4 _ 1/2
   b4 -> 不用寫，沒分配到上面都會算在這
   結論是： 1/4 , 1/3 , 1/2, 不寫

7. kube-proxy 使用 iptables 模式。你在 Pod 裡執行 `ping <ClusterIP>`，不通。
   (a) 這能證明 Service 壞了嗎？為什麼？ 不能，因為 Service是 <ip><port> ， ping 是 ICMP
   (b) 寫出正確的測試指令。 curl http://ip:port

8. 在 Pod 裡，`dig +short db` 沒有結果，但應用程式連 `db` 正常。
   (a) `dig` 實際查詢的名稱是什麼？ db.cluster.local
   (b) 寫出一個能查到結果的指令。 dig +search db

9. `curl https://10.97.0.11:6443` 出現 `certificate verify failed`。除了「CA 不受信任」，再寫出兩種可能原因。
   ans: 憑證過期，ip沒有在SAN名單內

## C. Container

10. 同事說「container 就是輕量的 VM」。
    (a) 指出最根本的差別。container 是在host 上的一個程序，VM有獨立的kernel。
    (b) namespace 和 cgroup 各負責什麼？namespace管能看到什麼，cgroup管能用多少

11. 一個 container 的 exit code 是 137。
    (a) 可能的兩種原因是什麼？ oom , signal kill
    (b) 用 `kubectl` 看哪個欄位分辨？ OOMKilled
    (c) 在 node 上用什麼指令找 kernel 的證據？ journalctl -k

12. 服務很慢，但沒有重啟。你懷疑被 CPU limit 限速。看哪個 cgroup 檔案的哪個欄位**證明**？ cpu.stat nr_period nr_throttle

13. ★ 三種情況各會發生什麼？
    (a) 刪除一個單獨建立的 Pod: Pod移除
    (b) 刪除 Deployment 管理的 Pod: ReplicaSet會起設定的Pod數量取代原來刪除的Pod
    (c) Pod 裡的程式每次啟動 3 秒後就自己結束: Pod停止

## D. 環境與分散式

14. ★ 叢集重開機後，worker 一直連不到 control plane，等了 10 分鐘還是一樣。
    (a) 最可能的原因是什麼？ ip 改變， 導致憑證上簽署的IP對不起來而連不上。
    (b) 用什麼指令確認？ ip dev eth0(完整指令沒有記)， 看ip有沒有變換

15. (a) 為什麼不能把 Multipass VM 的 DHCP 關掉？ 因為 multipass 是靠這個dhcp配發的ip連線到 vm
    (b) 為什麼改 `/etc/cloud/templates/hosts.debian.tmpl`，不直接改 `/etc/hosts`？ 因為 managed-hosts會覆蓋原本的/etc/hosts設定

16. 你執行 `sysctl -w net.ipv4.ip_forward=1`，畫面印出 `net.ipv4.ip_forward = 1`，但 Pod 之間還是不通。
    (a) 可能發生了什麼？ 不知道
    (b) 用什麼指令確認？ 不知道

17. ★ etcd 有 5 台。
    (a) 寫出 quorum 公式並代入數字。可以壞幾台？ floor((n-1)/2) -> 2
    (b) 加到 6 台，可以壞幾台？值得加嗎？ 2，不值得

18. 你的建立 script 執行到第 2 台失敗。為什麼「已存在就跳過」很重要？這個特性叫什麼？ 避免重複啟動同一個ip設定的VM，冪等部署，避免重複部署。

---

作答時間：＿＿ 分鐘

> 訂正：[[2026-12-30-phase0-retest-correction]]（20✅ 9⚠️ 6❌，未通過；補考 15 小題在訂正文件最後）
