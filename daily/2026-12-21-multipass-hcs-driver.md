# Multipass driver 從 VirtualBox 改成 HCS

> 日期：2026-12-21 ｜ 相關：[[00-k8s-roadmap]]、[[2026-12-21-multipass-storage-d-drive]]

## 結論

**在 Win10 Home 上改用 HCS driver。** VirtualBox driver 已經棄用，下個版本就會移除，而且沒有自動移轉。剛好目前沒有任何 VM，現在換成本最低。

## 為什麼要換

1. Multipass 1.17.2 每次執行都會警告：VirtualBox driver 已棄用，建議改用 HCS driver（`multipass set local.driver=hcs`）。[5]
2. 1.17.0 新增 **HCS（Host Compute System）driver**，主要好處是**支援所有 Windows 版本，包含 Home**；因此 VirtualBox 和 Hyper-V driver 在 Windows 上都改為棄用。[1]
3. **1.18 起不能再用 VirtualBox**。[2]
4. **VirtualBox 的 instance 沒有自動移轉路徑**。[1] 切換後，舊 driver 建的 VM 從新 driver 看不到，需要重建。[5]
5. 新安裝的 Multipass 在 Windows 上**預設就是 hcs**。[3]（我們的機器從 1.12 升級上來，設定沿用舊的 virtualbox。）

## 需求與本機狀況

| 需求（官方）[4] | 本機 |
|---|---|
| Windows 10/11 Home、Pro 或 Enterprise | Windows 10 家用版 ✅ |
| 至少 1809（October 2018 Update） | build 19045 ✅ |
| 開啟 **Virtual Machine Platform** 功能 | WSL 預設版本是 2（WSL2 需要這個功能），而且 HCS 成功建立了虛擬交換器 → 判斷已開啟 ✅ [5] |

- HCS 是 Windows 本身的 API，跟 Hyper-V Manager 不同，不需要 Pro 版。舊的 Hyper-V driver 才限定專業版。[6]

## 切換過程與踩雷（2026-12-21 實際發生）

```powershell
multipass set local.driver=hcs   # 不需要系統管理員權限；daemon 會自己重新啟動
```

1. **切換 driver 會中斷其他正在進行的 multipass 操作**：當時有一個 `multipass launch ... --name dev`（VirtualBox）正在下載 image，切換後被取消，`dev` 被清掉。[5]
   → **教訓：切換 driver 或重啟 daemon 前，先確認沒有其他視窗或 session 正在 launch。**
2. **daemon 重新啟動後 crash**：`multipassd.exe` 出現 `0xc0000005`（access violation），fault offset `0x25aeefb`。[5]
   - 同一個 offset 在 23:22:53 也出現過，當時還是 VirtualBox driver，所以**不是 HCS 造成的**，比較像 1.17.2 啟動時偶發的 crash。
   - 第一次 crash 後 Windows 依服務的復原設定自動重啟；這次服務停在 Stopped，不會自己恢復。
   - 一般權限無法 `Start-Service`（"Cannot open Multipass service"），需要**系統管理員 PowerShell**。
3. HCS 建立的網路：Windows System log 顯示建立了 Hyper-V 虛擬交換器 **`Multipass vNetwork (zone1)`**。[5] 這代表 HCS 用 Windows 內建的虛擬交換器，不是 VirtualBox 的 NAT。

## 修復步驟（系統管理員 PowerShell）

```powershell
Start-Service Multipass
multipass get local.driver        # 應為 hcs
multipass launch 24.04 --name lab --cpus 2 --memory 2G --disk 10G
multipass list                    # 看 lab 的 IPv4
```

如果服務又馬上停掉，到事件檢視器 → Windows 記錄 → 應用程式，篩選來源 `Multipass` 和 `Application Error`。

## 驗證結果（2026-12-21，用 `lab` 和臨時 VM `probe` 實測）[9]

- [x] 以系統管理員權限 `Start-Service Multipass` 後，daemon 正常運作，`local.driver` = `hcs`，成功建立 `lab`
- [x] **磁碟放在 D:**：建立 `lab` 後 D: 剩餘空間從 343.15 GB 降到 338.6 GB（約 4.5 GB），C: 只少約 0.5 GB → `MULTIPASS_STORAGE` 對 HCS 有效
- [x] **網路**：

  | 項目 | 結果 | 對 K8s 的意義 |
  |---|---|---|
  | 網卡數 | **只有一張** `eth0`，`10.97.0.0/24`，gateway `10.97.0.1` | ✅ VirtualBox 的「kubeadm 選錯 IP」問題不存在 |
  | VM → 外網 | ✅（`curl https://cloud-images.ubuntu.com/` 回 200） | 可以 apt、拉 image |
  | Windows host → VM | ✅ ping 通 | Windows 的 kubectl 可以直接連 apiserver |
  | **VM ↔ VM** | ✅ 雙向 ping 通，TCP 22 可連 | ✅ **多 node 叢集的前提成立**，不需要加第二張網卡 |
  | VM 之間用名稱互找 | ❌ `getent hosts lab` 查不到 | 叢集內要用 IP，或自己寫 `/etc/hosts` |
  | **重開機後 IP** | ❌ **每次都會變**：`probe` 從 `.74` → restart 後 `.20` → stop/start 後 `.128` | ⚠️ **Phase 1 的頭號風險**，見下方 |

- [x] VM 預設：**沒有 swap**（`swapon --show` 是空的）、**cgroup v2**（`/sys/fs/cgroup` 是 `cgroup2fs`）、Ubuntu 24.04.5、kernel 6.8 → kubeadm 的 swap 前置作業可以略過，但 Phase 1 還是要練 A3 的指令
- [ ] `multipass networks` 和 `launch --network` 在 Windows HCS 下能不能用（官方沒寫 [8]，目前不需要，所以沒測）
- [ ] Windows 重開機後，`10.97.0.0/24` 這段網路本身會不會變

## ⚠️ 新風險：VM 的 IP 不固定（Phase 1 前一定要解決）

kubeadm 會把 control plane 的 IP 寫進 apiserver 憑證（SAN）、kubeconfig、etcd 設定；每個 node 也以 IP 註冊。**VM 重開機換了 IP，叢集就會壞**，而且是很難排除的那種壞法。

> ✅ **已解決（2026-12-28 實測）**：保留 DHCP，再用 netplan 多加一個固定 IP。關掉 DHCP 會讓 Multipass 找不到 VM。做法、比較與來源見 [[2026-12-28-day5-multipass-cloud-init]]。

當時列的做法（留作對照）：
1. 在 VM 裡用 **netplan 設定靜態 IP**，選 `10.97.0.0/24` 中 DHCP 不會發的位址（要先查 DHCP 範圍）
2. 讓 kubeadm 用**名稱**而不是 IP：`--control-plane-endpoint` 加上每台 VM 的 `/etc/hosts`，IP 變了只要改 hosts（但憑證 SAN 和 node IP 的問題還在）
3. 查 Multipass HCS 有沒有提供固定 IP 或保留 DHCP 租約的設定

暫時的做法：**學習期間盡量不要重開 VM**；一定要重開時，用 `multipass list` 確認新 IP。

## 從 Windows Git Bash 執行 multipass 的三個坑（2026-12-23、12-27 實測）[10]

1. **用 stdin 把 script 傳進 VM 會卡住**：`multipass exec lab -- bash -s < x.sh` 時，VM 裡的 `bash -s` 一直等輸入，script 完全沒執行。改用 `multipass transfer x.sh lab:/home/ubuntu/x.sh`，再 `multipass exec lab -- bash /home/ubuntu/x.sh`。
2. **VM 路徑被改寫**：Git Bash 會把 `/home/ubuntu/x.sh` 變成 `C:/Program Files/Git/home/ubuntu/x.sh`。先執行 `export MSYS_NO_PATHCONV=1`。

3. **`multipass transfer` 不要用 `C:/...`**（2026-12-27 實測）：`C:` 會被當成 instance 名稱，出現 `Cannot specify an instance name for both source and destination`。先切到該資料夾用相對路徑；PowerShell 的 `C:\...` 反斜線路徑可以用。

## References

1. Multipass v1.17.0 release notes — "New features & improvements" > "New Host Compute System (HCS) driver on Windows"，https://github.com/canonical/multipass/releases/tag/v1.17.0 （2026-12-21 讀取）
2. Multipass docs — Explanation > Driver > "Deprecated drivers"（"as of Multipass version 1.18, VirtualBox is no longer available"），https://canonical.com/multipass/docs/latest/explanation/driver/
3. Multipass docs — How-to > Set up the driver > "Default driver"，https://canonical.com/multipass/docs/latest/how-to-guides/customise-multipass/set-up-the-driver/
4. Multipass docs — Explanation > Platform > "Minimal requirements"，https://canonical.com/multipass/docs/latest/explanation/platform/
5. 本機實測 2026-12-21 23:22–23:30：`multipass` CLI 輸出（含棄用警告）、Windows 事件檢視器 Application log（Provider: Multipass、Application Error）、System log（Service Control Manager、Hyper-V-VmSwitch）、`wsl --status`
6. Multipass docs — How-to > Migrate from Hyper-V to HCS on Windows，https://canonical.com/multipass/docs/latest/how-to-guides/customise-multipass/migrate-from-hyperv-to-hcs-on-windows/
7. Multipass docs — Configure where Multipass stores external data（Windows 步驟只提到 Hyper-V Manager，沒提 HCS），https://canonical.com/multipass/docs/latest/how-to-guides/customise-multipass/configure-where-multipass-stores-external-data/
8. Multipass docs — Set up custom networking（`--network` 範例只有 Linux/macOS），https://canonical.com/multipass/docs/latest/how-to-guides/manage-instances/set-up-custom-networking/
9. 本機實測 2026-12-21：`multipass list` / `info`、VM 內 `ip -br addr`、`ip route`、`resolvectl dns`、`curl`、`swapon --show`、`stat -fc %T /sys/fs/cgroup/`；Windows `ping 10.97.0.142`；`lab` ↔ `probe` ping 和 `/dev/tcp` 測試；`probe` restart、stop/start 後的 `multipass list`；前後的 `Get-PSDrive` 剩餘空間
10. 本機實測 2026-12-23、2026-12-27：Git Bash 執行 `multipass exec` / `transfer` 的輸出，以及 VM 內 `ps` 顯示閒置的 `bash -s`
