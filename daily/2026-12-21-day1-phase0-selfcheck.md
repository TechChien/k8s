# Day 1 — Phase 0 必備知識自我檢測

日期：2026-12-21
目的：找出必備知識的缺口，用來決定 Phase 0 要補哪些項目、補多久。這份**不是考試**。

## 作答規則

1. **不要查資料**：查了就測不出真實程度。
2. **不會就寫「不會」**，不要用記得的名詞硬猜。「不會」是有用的資訊；猜錯會讓 Phase 0 漏補該補的地方。
3. **只記得一半就寫一半**，並標註「不確定」。
4. 寫在每題的「答：」後面，或直接在對話裡回答（註明題號）。

---

## A. Linux

**A1.** kubelet（一個 systemd service）啟動失敗。你會用哪兩個指令分別看它的**狀態**和 **log**？

答：

**A2.** `kill <pid>` 和 `kill -9 <pid>` 差在哪？程式收到這兩種訊號時，各自有沒有機會做清理（例如把處理到一半的請求做完）？

答：

**A3.** 怎麼**立刻**關閉 swap？怎麼讓它**重開機後**仍然保持關閉？

答：

**A4.** 一台 Linux 機器磁碟滿了，你會用什麼指令找出是哪個目錄佔最多空間？

答：

---

## B. 網路

**B1.** `10.244.0.0/16` 總共包含幾個 IP 位址？`10.244.1.0/24` 在不在它的範圍內？

答：

**B2.** 兩台機器分別是 `192.168.1.10/24` 和 `192.168.2.10/24`，接在同一台 switch 上。它們可以直接互通嗎？如果不行，缺什麼？

答：

**B3.** NAT 是什麼？SNAT 和 DNAT 各舉一個實際例子（例如家裡的路由器、port forwarding）。

答：

**B4.** 你在瀏覽器輸入 `www.example.com` 後，在送出 HTTP 請求之前，DNS 解析大致經過哪些步驟？Linux 上是哪個檔案決定要問哪台 DNS server？

答：

**B5.** L4 Load Balancer 和 L7 Load Balancer 差在哪？哪一種可以依照 URL path（`/api` vs `/web`）把流量分到不同後端？

答：

**B6.** `curl https://some-site` 出現 `certificate verify failed`，列出兩種可能原因。

答：

---

## C. Container

**C1.** Container 和 VM 的根本差異是什麼？Container 的「隔離」和「資源限制」分別靠哪兩個 Linux kernel 機制？

答：

**C2.** 用你熟悉的語言寫一個 **multi-stage** Dockerfile（大致寫對即可），並說明為什麼要用 multi-stage。

答：

```dockerfile

```

**C3.** 一個 container 被 `OOMKilled`。是誰把它殺掉的？依據是什麼？

答：

**C4.** Image 是由一層一層的 layer 組成。為什麼 Dockerfile 通常把 `COPY package.json` 和 `RUN npm install` 放在 `COPY . .` 之前？

答：

---

## D. 虛擬化 / Multipass

**D1.** VM 網路有 NAT、Bridged、Host-only 三種模式：
- 哪一種能讓區網內**其他電腦**連到 VM？
- 哪一種只有 **host 和 VM 之間**能互通？
- 兩台都只有 NAT 網卡的 VM，為什麼通常不能互連？

答：

**D2.** cloud-init 是用來做什麼的？

答：

---

## E. 工具與格式

**E1.** 下面這段 YAML 實際上定義了幾個 container？有沒有錯？錯在哪？

```yaml
containers:
- name: web
  image: nginx
  ports:
  - containerPort: 80
- name: sidecar
image: busybox
```

答：

**E2.** 寫一行（或幾行）Bash：對 `cp1`、`w1`、`w2` 三台 multipass VM 都執行 `uptime`。

答：

```bash

```

---

## F. 分散式系統概念

**F1.** 用你自己的話解釋「desired state + reconciliation loop」。舉例：一個 Deployment 設定 `replicas: 3`，你手動刪掉其中 1 個 Pod，接下來會發生什麼？為什麼？

答：

**F2.** etcd 叢集為什麼通常是奇數台？3 台最多能壞幾台還能寫入？4 台呢？

答：

---

## 批改結果

已批改（作答在對話中進行，原始答案收錄於訂正文件）→ [[2026-12-21-day1-phase0-correction]]

結果：7✅ 9⚠️ 4❌｜最強：網路｜最大缺口：Container 底層原理（namespace/cgroup）
