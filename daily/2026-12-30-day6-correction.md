# Day 6 — Dockerfile：驗收題訂正

日期：2026-12-30
題目與教材：[[2026-12-29-day6-dockerfile]] ｜ 路線圖：[[00-k8s-roadmap]] ｜ 下一步：[[2026-12-29-phase0-retest]]

判定標記：✅ 正確　⚠️ 方向對，但不完整或有錯　❌ 錯誤

---

## 總覽：11 小題，6✅ 3⚠️ 2❌（預測 8 題：6 對、1 錯、1 題看不出意思）

| 題 | (a) | (b) | (c) | 差在哪裡 |
|---|---|---|---|---|
| 1. multi-stage | ✅ | ❌ | — | build **會成功**，執行時才失敗 |
| 2. Node.js Dockerfile | ✅ | ⚠️ | — | 順序對，但 build 不過，`CMD` 也不能執行 |
| 3. 刪 Pod 等 30 秒 | ✅ | ❌ | ✅ | 要改的是 `start.sh` 的最後一行，不是 `ENTRYPOINT` |
| 4. distroless | ✅ | ✅ | — | |
| 5. `latest` | ⚠️ | ⚠️ | — | `latest` 不一定是最新版；沒寫出實際寫法 |

### 觀察到的模式

1. **Day 1 的缺口補起來了**：`COPY --from=builder` 自己寫出來了，multi-stage 的「目的」也答對了。
2. **原理懂，但修法放錯位置**：Q2(b)、Q3(b) 是同一個錯。你知道要用 `exec`，但把它寫進 JSON 陣列裡。`exec` 是 **shell 的內建指令** [8]，只能寫在 shell script 或 shell form 裡。
3. **寫完沒執行（Day 3、Day 5 也有）**：Q2(b)、Q3(b) 各 build、run 一次就會發現。

---

## 預測

- 實驗 2：`hello:v1` 猜 1G，實際 **20.3MB**。最終 image 的大小看**最後一個 `FROM`**，前面 stage 的 Go 工具不會算進來。
- 實驗 3：只寫了 no / no / yes / yes，看不出是指「`CACHED`」還是「重做」。指「重做」就全對；指 `CACHED` 就全部相反。Q2(a) 答對了，所以應該是前者。下次直接寫 `CACHED` 或「重做」。
- 其他全對。實驗 5 能分清楚「都是 137，但 `OOMKilled` 不同」，這是 Day 2 的弱點。

---

## Q1 multi-stage

**Dockerfile ✅** 可以用，只少了需求第 6 點的 `EXPOSE 8080`（只是說明，不影響執行 [1]）。

**(a) ✅** 補充：除了縮小，可能有漏洞的東西也更少。用詞是縮小 image 的**大小**，不是「版本」。

**(b) ❌**
> 你的答案：不會，因為沒有編譯後的檔案

題目問兩件事，**build 會成功，執行才失敗**。實測 [2]：

| 階段 | 結果 |
|---|---|
| `docker build` | 成功，`rc=0` |
| `docker run` | 失敗，`rc=127`：`exec: "/app": stat /app: no such file or directory` |

- build 不會檢查 `ENTRYPOINT` 指的檔案存不存在。
- `builder` 那個 stage 甚至**完全沒有執行**：BuildKit 只 build 最終 stage 有依賴的 stage [3]。所以連程式編譯錯誤都不會發現。

這和你做實驗 2 時遇到的錯誤訊息一模一樣。**以後看到 `stat ...: no such file`，先查檔案有沒有真的複製進 image。**

## Q2 Node.js

**(a) ✅** `COPY . .` 在前面，任何檔案改變都會讓後面的 `npm ci` 重做。

**(b) ⚠️** 先複製套件清單、再 `COPY . .`，這個順序是對的。但有兩個錯：

**錯 1：少了 `package-lock.json`，build 就會失敗。** `npm ci` 一定要有 lock 檔 [4]。實測 [2]：
```
npm error The `npm ci` command can only install with an existing package-lock.json
```

**錯 2：`CMD ['exec','npm','start']` 不能執行。** 實測 [2]：

| 寫法 | 結果 |
|---|---|
| `CMD ['exec','npm','start']` | `/bin/sh: [exec,npm,start]: not found`，exit 127 |
| `CMD ["exec","npm","start"]` | `exec: not found`，exit 127 |
| `CMD ["node","server.js"]` | ✅ `pid=1`，收到 SIGTERM 後正常收尾 |

- 單引號不是合法的 JSON，Docker 會把整行當成 **shell form** [1]。
- 改成雙引號也不行：exec form 不經過 shell [1]，所以會去找一個叫 `exec` 的**執行檔**，但它不存在。

正確寫法：
```dockerfile
FROM node:22
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
CMD ["node", "server.js"]
```
（`server.js` 換成你的程式進入點。）實測只改 `server.js` 再 build，`npm ci` 是 `CACHED` [2]。

> [!note] 為什麼不用 `npm start`
> 官方建議直接執行 `node`，讓 signal 送到 Node.js，而不是被 npm 吃掉 [5]。不過我用 `node:22-alpine` 實測，`CMD npm start` 和 `CMD ["npm","start"]` 這次**都有**正常收尾，但 `node` 是 `pid=18`，不是 1。會不會轉送要看 npm 和 shell，直接執行 `node` 就不用依賴它們。
> 程式本身也要處理 SIGTERM。官方說 Node.js 不是設計來當 PID 1 的，可以加 `--init` [5]。

## Q3 刪 Pod 等滿 30 秒

**(a) ✅** PID 1 是 shell，不會把 SIGTERM 轉給 app。

**(b) ❌**
> 你的答案：改 ENTRYPOINT `["exec /start.sh"]`

要改的是 **`start.sh` 的最後一行**：`/app` → **`exec /app`**。`ENTRYPOINT ["/start.sh"]` 不用動。

實測四種寫法 [2]：

| 寫法 | 結果 |
|---|---|
| `ENTRYPOINT ["exec /start.sh"]`（你的） | 無法啟動：`stat exec /start.sh: no such file` |
| `ENTRYPOINT ["exec","/start.sh"]` | 無法啟動：`"exec": executable file not found` |
| `ENTRYPOINT exec /start.sh`，script 不改 | 能啟動，但 `/app` 是 `pid=8`，停止等到逾時，exit **137** |
| **`start.sh` 最後一行改 `exec /app`** | ✅ `/app` 是 `pid=1`，**0.8 秒**，exit **0**，log 有 `bye` |

第三種最值得想清楚：`exec` 確實有執行，但它只是讓 `start.sh` 成為 PID 1，`start.sh` 又把 `/app` 當成子程序啟動。**問題出在「誰啟動 `/app`」，就要在那裡修。**

**(c) ✅** 137

## Q4 distroless 全對

(a) 補充：`kubectl exec` 本身沒壞，是 image 裡沒有 `sh` 可以執行。要除錯就用 **`kubectl debug`**，加一個帶工具的臨時 container [6]。

(b) 錯字：曝顯 → 曝險。

## Q5 `myapp:latest`

**(a) ⚠️**
> 你的答案：latest 是動態指標，會指向最新版本

「會變動」是對的，但有兩點要修正：
- **`latest` 不保證是最新版**。它只是沒寫 tag 時的預設名稱 [7]。有人 push `v2` 但沒有更新 `latest`，它就還是舊的。
- 題目問「有什麼問題」，要講**後果**：很難知道正在執行哪一版，也很難 rollback [7]。

**(b) ⚠️** 「固定版本」方向對，但題目問怎麼寫：
```yaml
image: myapp:v1.2.3                  # 一般做法：每次發佈都用新的 tag
image: myapp@sha256:<digest>         # 最嚴格：tag 可以被覆蓋，digest 不會變
```

---

## 一定要記住的四句話

1. **build 成功不代表能執行**：build 不檢查 `ENTRYPOINT` 的檔案存不存在，一定要 `docker run` 一次。
2. **`exec` 是 shell 的內建指令**：寫在 script 的最後一行，不能放進 `["..."]`。
3. **exec form 是 JSON**：一定用雙引號，每個參數分開寫。
4. **`npm ci` 需要 `package-lock.json`**，兩個檔案要一起先複製。

## 再試一次（不看上面）

1. `CMD ['python','app.py']` 會發生什麼？怎麼改？不是正確的JSON syntax, CMD python app.py
2. `entrypoint.sh` 的內容是「先跑 migration，再執行 `/server`」。寫出整支 script，讓 `/server` 收得到 SIGTERM。不知道 migration是什麼
3. `docker build` 成功，但 `docker run` 出現 `stat /server: no such file or directory`。寫出你會先檢查的兩件事。 檢查 /server 有沒有複製進去。

---

## 再試一次：訂正（2026-12-30）

3 題：0✅ 2⚠️ 1❌。全部在本機 `lab` 實測 [9]。

| 題 | 判定 | 差在哪裡 |
|---|---|---|
| 1. `CMD ['python','app.py']` | ⚠️ | 原因對；但改法是 shell form，python 不是 PID 1，收不到 SIGTERM |
| 2. migration + `/server` | ❌ | 沒寫；看不懂題目用語 |
| 3. `stat /server` | ⚠️ | 只寫一件事，也沒寫怎麼檢查 |

**模式**：Q1 是同一個弱點換個樣子。上次是「`exec` 放錯地方」，這次是「JSON 寫錯 → 乾脆不用 JSON」。修法要保留 exec form，只把**引號**改對。

### 再 Q1 ⚠️

「不是合法 JSON」對。補上**會發生什麼**：Docker 把整行當 shell form [1]，`/bin/sh` 去找一個叫 `[python,app.py]` 的指令，啟動就失敗。

改法比較 [9]：

| 寫法 | 結果 |
|---|---|
| `CMD ['python','app.py']`（題目） | `/bin/sh: 1: [python,app.py]: not found`，exit **127** |
| `CMD python app.py`（你的） | 能跑，但 process 是 `/bin/sh -c python app.py` → `python`（`pid=7`）。`docker stop` 等 **12.5 秒**，exit **137**，log 沒有 `bye` |
| **`CMD ["python", "app.py"]`** | ✅ `pid=1`，**1.8 秒**，exit **0**，log 有 `bye` |

- 你的寫法就是 Q3 的老問題：PID 1 是 shell，SIGTERM 到不了 python，等到逾時被 SIGKILL。
- 這個 image 的 `/bin/sh` 是 `dash`，實測它**沒有**直接 exec python [9]，所以不能指望 shell 幫你。
- 一句話：**JSON 寫錯就改成雙引號，不要改成 shell form。**

### 再 Q2 ❌

**migration 是什麼**：資料庫結構的變更，例如建表、加欄位。app 新版本要用新欄位，所以**啟動前要先跑完**。例如 Django 的 `python manage.py migrate` [10]。它是「跑完就結束」的程式，不是一直跑的 server。

答案：

```sh
#!/bin/sh
set -e            # migration 失敗就整支結束，不要啟動 server
/migrate          # 一般子程序：要等它跑完
exec /server      # 最後一行：取代 shell，/server 變成 PID 1
```

重點只有一個：**只有最後一行用 `exec`**。migration 不能 `exec`，因為 `exec` 會取代 shell [8]，後面的 `/server` 就永遠不會執行。

實測（用 python 模擬 migrate 和 server）[9]：

| script | 結果 |
|---|---|
| `set -e` + migrate + `exec server` | ✅ migrate `pid=7` 跑完，server `pid=1`，**1.6 秒**，exit **0** |
| migrate + `server`（沒有 `exec`） | server `pid=8`，等 **11.9 秒**，exit **137** |
| 有 `set -e`，migrate 失敗 | 印出 `migrate FAILED`，container 直接 exit **1**，server 沒有啟動 ✅ |
| **沒有** `set -e`，migrate 失敗 | 印出 `migrate FAILED`，**server 照樣啟動** ⚠️ |

最後一列很危險：資料庫沒更新，新版程式卻上線了。`set -e` 讓指令失敗時 shell 立刻結束 [11]。

> [!note] 到 K8s 之後
> migration 常改用 **init container**：它會在 app container 啟動前跑完 [12]。這樣 `entrypoint.sh` 只要 `exec /server`。

### 再 Q3 ⚠️

「檢查 `/server` 有沒有複製進去」是第一件事，但要說**怎麼查**。第二件事是 **`ENTRYPOINT` 寫的路徑對不對**。

實測：把檔案複製到 `/app/server`，但 `ENTRYPOINT ["/server"]` [9]：

```
build rc=0
exec: "/server": stat /server: no such file or directory      → rc=127
```

| 檢查 | 指令 | 實測看到 |
|---|---|---|
| 1. 檔案在 image 的**哪個路徑** | `docker create` 後 `docker export <id> \| tar -t \| grep server` [13] | `app/server`，不是 `/server` |
| 2. image 要執行**哪個路徑** | `docker image inspect -f '{{json .Config.Entrypoint}}' <image>` [14] | `["/server"]` |

兩個對不起來，就是答案。用 `docker export` 是因為 `scratch` 和 distroless 沒有 `ls`，不能 `docker run ... ls`。

常見原因：
- 少了 `COPY --from=builder`（Q1(b) 那題）
- builder 裡的來源路徑錯了，例如 `go build -o /out/server`，卻寫 `COPY --from=builder /src/server`
- 複製到別的目錄，或 `ENTRYPOINT` 用相對路徑卻和 `WORKDIR` 對不上

> [!tip] 長得很像的另一種錯
> 檔案**存在**，但它是動態連結的程式（需要 `/lib64/ld-linux-x86-64.so.2`），放進 `scratch` 就會出現：
> ```
> exec /server: no such file or directory      → rc=255
> ```
> 沒有 `stat`，而且是 container 啟動後才印出來 [9]。這時要改成靜態編譯，例如 Go 用 `CGO_ENABLED=0` [15]。

### 這次要記住的三句話

1. **exec form 寫錯就修引號**：`["python", "app.py"]`，不要改成 shell form。
2. **script 只有最後一行 `exec`**，前面加 `set -e`。
3. **`stat X: no such file` → 對兩個路徑**：檔案實際在哪（`docker export | tar -t`），`ENTRYPOINT` 寫哪（`docker image inspect`）。

---

## References

1. Docker — Dockerfile reference（"The exec form is parsed as a JSON array, which means that you must use double-quotes (") around words, not single-quotes (')."；"The shell form automatically uses a command shell, whereas the exec form does not."；`EXPOSE`），https://docs.docker.com/reference/dockerfile/
2. 本機實測 2026-12-30，外出那台 PC 的 `lab`（Ubuntu 24.04、Docker 29.1.3）：以使用者的 `Dockerfile` 刪掉 `COPY --from` 後 build、run；四種 `ENTRYPOINT` 寫法和五種 `CMD` 寫法各 run 一次並 `docker stop`。Node.js 使用 `node:22-alpine` 和自製的 `server.js`。時間每次會不同
3. Docker — Multi-stage builds（"BuildKit only builds the stages that the target stage depends on."），https://docs.docker.com/build/building/multi-stage/
4. npm — npm ci（"The project must have an existing package-lock.json or npm-shrinkwrap.json."），https://docs.npmjs.com/cli/v11/commands/npm-ci
5. Node.js Docker 團隊 — Best Practices > CMD、Handling Kernel Signals（"it causes exit signals such as SIGTERM and SIGINT to be received by the Node.js process instead of npm swallowing them"；"Node.js was not designed to run as PID 1"），https://github.com/nodejs/docker-node/blob/main/docs/BestPractices.md
6. Kubernetes — Debug Running Pods > ephemeral debug container，https://kubernetes.io/docs/tasks/debug/debug-application/debug-running-pod/
7. Kubernetes — Images（避免在正式環境使用 `:latest`、沒寫 tag 時的預設值、digest），https://kubernetes.io/docs/concepts/containers/images/
8. exec — POSIX exec(1p)（"it shall replace the shell with command without creating a new process"），https://man7.org/linux/man-pages/man1/exec.1p.html ；是內建指令：本機 Bash 5.2 `type exec` 輸出 `exec is a shell builtin`
9. 本機實測 2026-12-30，**這台 PC** 的 `lab`（Ubuntu 24.04；Docker 29.1.3 為 `docker.io` 套件，今天為了這次實測才裝；BuildKit 用 `docker-buildx` 0.30.1）。base image `python:3.12-slim`（`/bin/sh -> dash`）；`app.py` 印出自己的 PID、收到 SIGTERM 印 `bye`；每個 container 跑 3 秒後 `docker stop`（預設等 10 秒再 SIGKILL）。Q3 用 `FROM scratch`，把 Ubuntu 的 `/bin/ls`（動態連結）當作 `/server`。秒數每次會不同
10. Django — Migrations（"Migrations are Django's way of propagating changes you make to your models (adding a field, deleting a model, etc.) into your database schema."），https://docs.djangoproject.com/en/stable/topics/migrations/
11. POSIX — set(1p) `-e`：指令失敗時 shell 立刻結束，https://man7.org/linux/man-pages/man1/set.1p.html
12. Kubernetes — Init Containers（init container 會在 app container 啟動前執行完畢），https://kubernetes.io/docs/concepts/workloads/pods/init-containers/
13. Docker — docker container export（把 container 的檔案系統輸出成 tar），https://docs.docker.com/reference/cli/docker/container/export/
14. Docker — docker image inspect（`--format` 取出 `.Config.Entrypoint`），https://docs.docker.com/reference/cli/docker/image/inspect/
15. Go — cgo（`CGO_ENABLED` 控制是否使用 cgo；關掉後不會連結 C 函式庫），https://pkg.go.dev/cmd/cgo ；Docker 的 Go 範例也用 `CGO_ENABLED=0 GOOS=linux go build`，https://docs.docker.com/guides/golang/build-images/
