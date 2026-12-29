#!/usr/bin/env bash
set -eu
# TODO 1：for 迴圈，entry 依序是 cp1:10.97.0.11、w1:10.97.0.21、w2:10.97.0.22
entries="cp1:10.97.0.11 w1:10.97.0.21 w2:10.97.0.22"
for entry in $entries;
do
  name="${entry%%:*}"      # 冒號前面，例如 cp1
  ip="${entry#*:}"         # 冒號後面，例如 10.97.0.11

  # TODO 2：用 sed 把 node.tmpl.yaml 的 __IP__ 換成 $ip，輸出到 "$name.yaml"
  #         想一想：sed 要用單引號還是雙引號？（Day 3 Q6）
  sed "s/__IP__/$ip/g" node.tmpl.yaml > "$name.yaml"
  # TODO 3：如果這台 VM 已經存在，就印訊息並跳過（continue）
  #         提示：multipass info "$name" 的 exit code，存在時是 0
  if multipass info "$name" > /dev/null 2>&1; then
     echo "$name already exists, skip"
     continue
  fi
  # TODO 4：multipass launch 24.04，--cpus 2 --memory 2G --disk 10G，加上 --name 和 --cloud-init
  multipass launch 24.04 --cpus 2 --memory 2G --disk 10G --name "$name" --cloud-init "$name.yaml"
done
# 迴圈結束
multipass list
