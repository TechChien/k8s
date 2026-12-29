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
#check_port() { [ -z "$(ss -tulnp | grep $1)" ]; }

ports="6443 10250"
for p in $ports;
do
  check "port $p free" port_free $p
done

echo "failed: $fail"
# TODO 5：fail 是 0 時，script 的 exit code 要是 0；否則非 0
[ "$fail" -eq 0 ]
