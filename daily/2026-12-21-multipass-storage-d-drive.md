# Multipass 存放位置改到 D:

> 日期：2026-12-21 ｜ 相關：[[00-k8s-roadmap]]（Day 2 要開 Ubuntu 24.04 VM，Phase 1 之後要開多台 node）

## 結論

可以。Multipass 用 **`MULTIPASS_STORAGE` 環境變數**（系統層級，給 `multipassd` 服務讀）決定 image 快取和 instance 磁碟放哪裡。預設在 Windows 是 `C:\ProgramData\Multipass`。[1]

## 本機現況（2026-12-21 實測）

| 項目 | 值 |
|---|---|
| Multipass 版本 | 1.12.2（最新為 1.17.2）[2] |
| driver | `virtualbox`（Windows 10 Home 沒有 Hyper-V，只能用 VirtualBox）|
| 既有 instance | `chipper-cub`，Ubuntu 20.04，Stopped |
| C: 剩餘 | 33.5 GB |
| D: 剩餘 | 343.2 GB |
| `MULTIPASS_STORAGE` | 未設定 |

## 步驟（系統管理員 PowerShell）[1]

```powershell
multipass stop --all
Stop-Service Multipass
New-Item -ItemType Directory -Path "D:\Multipass"
Set-ItemProperty -Path "HKLM:System\CurrentControlSet\Control\Session Manager\Environment" -Name MULTIPASS_STORAGE -Value "D:\Multipass"
Copy-Item -Path "C:\ProgramData\Multipass\*" -Recurse -Force -Destination "D:\Multipass"
Start-Service Multipass
```

- 官方說要用 **Copy**（不是 Move），避免權限問題。[1]
- **Multipass 不會自動搬既有資料**。不複製的話，image 要重新下載，instance 要重建。[1]
- 複製後，既有 instance 要手動改路徑：`<path>/data/vault/multipassd-instance-image-records.json` 裡每個 instance 的 `"path"`。官方另外只寫了 Hyper-V Manager 要改磁碟路徑，**沒有寫 VirtualBox 怎麼處理**。[1]
- 解除安裝 Multipass **不會刪除**自訂位置的資料，要自己刪。[1]
- 改回預設：`Remove-ItemProperty ... -Name MULTIPASS_STORAGE`，再把資料複製回 `C:\ProgramData\Multipass`。[1]

## 我的選擇：不搬舊的，直接重建

`chipper-cub` 是 20.04，Day 2 本來就要 24.04。直接刪掉舊的，設好 D: 再重開新的，就不用處理 VirtualBox 的手動改路徑（官方沒寫，風險最高的一段）。

```powershell
multipass delete --purge chipper-cub     # 確認裡面沒有要留的東西再做
# 然後執行上面的完整步驟，包含 Copy-Item（不能省，見下方「踩雷」）
multipass launch 24.04 --name dev --cpus 2 --memory 4G --disk 20G
```

## 踩雷：略過 Copy-Item → 認證失敗 + driver 被重設（2026-12-21 實際發生）

照上面「不搬舊的」做法略過 Copy-Item 後，`multipass launch` 報 `cannot connect to the multipass socket`，接著 `multipass list` 報：

```
The client is not authenticated with the Multipass service.
Please use 'multipass authenticate' before proceeding.
```

**原因**：`C:\ProgramData\Multipass` 不只放 VM 磁碟，還放 daemon 的設定和「受信任 client 憑證」清單。新位置是空的，所以：

1. daemon 不認得我的使用者 → 認證失敗。官方文件特別寫了要複製，才能避免 "unauthenticated-user and permission issues"。[1]
2. 設定檔（新位置是 `D:\Multipass\multipassd.conf`）是空的 → `local.driver` 回到預設的 Hyper-V。事件記錄寫著 `Hypervisor health check failed: Hyper-V is not available on this edition of Windows 10`，Windows 10 Home 用不了。[4]

**修正**：Copy-Item 那一步**不能省**，就算不要舊 VM 也要複製。系統管理員 PowerShell：

```powershell
Stop-Service Multipass
Copy-Item -Path "C:\ProgramData\Multipass\*" -Recurse -Force -Destination "D:\Multipass"
Start-Service Multipass
multipass get local.driver    # 應該是 virtualbox，不是的話：multipass set local.driver=virtualbox
```

**學到的**：換 storage 位置 = 換掉 daemon 的整個狀態（設定、認證、image、instance），不只是換磁碟位置。所以上面「我的選擇」那段要修正：舊 VM 可以不要，但複製不能省。

## 待驗證

- [x] daemon 狀態確實寫到 D:：事件記錄顯示 daemon 寫入 `D:/Multipass/data\az-manager.json`、`D:/Multipass/data/virtualbox/multipassd-vm-instances.json`、`D:/Multipass/cache/...`（2026-12-21 23:22–23:26）。例外：gRPC root 憑證仍讀自 `C:\ProgramData\Multipass\data\multipass_root_cert.pem`。
- 之後已改用 HCS driver，後續驗證改在 [[2026-12-21-multipass-hcs-driver]] 追蹤。

- [ ] 設好後，D:\Multipass 底下真的出現新 instance 的磁碟檔（`Get-ChildItem D:\Multipass -Recurse -File | Sort Length -Desc | Select -First 5`）
- [ ] VirtualBox driver 是否完全遵守 `MULTIPASS_STORAGE`（官方文件沒提 VirtualBox；需要管理員權限才看得到 `C:\ProgramData\Multipass` 內容，本次以一般權限沒看到）

## 旁支發現

`C:\Users\user\VirtualBox VMs` 裡有約 130 GB 自己建的 VirtualBox VM（webServer 68 GB 最大）。C: 空間緊張的主因是這些，不是 Multipass。可以用 VirtualBox 的「移動」功能把 VM 搬到 D:（VirtualBox 6.0 以後才有）。[3]

## References

1. Canonical, "Configure where Multipass stores external data" — https://canonical.com/multipass/docs/en/latest/how-to-guides/customise-multipass/configure-where-multipass-stores-external-data/ ；原始檔 https://raw.githubusercontent.com/canonical/multipass/main/docs/how-to-guides/customise-multipass/configure-where-multipass-stores-external-data.md （2026-12-21 讀取）
2. `multipass version` 輸出，本機 2026-12-21；release https://github.com/canonical/multipass/releases/tag/v1.17.2
3. Oracle VirtualBox User Manual, "Moving a Virtual Machine" — https://www.virtualbox.org/manual/ （未在本次讀取驗證，搬之前先確認）
4. 本機 Windows 事件檢視器 Application log（Provider: Multipass），2026-12-21 23:11；`multipass list` 輸出
