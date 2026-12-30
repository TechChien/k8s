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

## References

1. Docker — Dockerfile reference（"The exec form is parsed as a JSON array, which means that you must use double-quotes (") around words, not single-quotes (')."；"The shell form automatically uses a command shell, whereas the exec form does not."；`EXPOSE`），https://docs.docker.com/reference/dockerfile/
2. 本機實測 2026-12-30，外出那台 PC 的 `lab`（Ubuntu 24.04、Docker 29.1.3）：以使用者的 `Dockerfile` 刪掉 `COPY --from` 後 build、run；四種 `ENTRYPOINT` 寫法和五種 `CMD` 寫法各 run 一次並 `docker stop`。Node.js 使用 `node:22-alpine` 和自製的 `server.js`。時間每次會不同
3. Docker — Multi-stage builds（"BuildKit only builds the stages that the target stage depends on."），https://docs.docker.com/build/building/multi-stage/
4. npm — npm ci（"The project must have an existing package-lock.json or npm-shrinkwrap.json."），https://docs.npmjs.com/cli/v11/commands/npm-ci
5. Node.js Docker 團隊 — Best Practices > CMD、Handling Kernel Signals（"it causes exit signals such as SIGTERM and SIGINT to be received by the Node.js process instead of npm swallowing them"；"Node.js was not designed to run as PID 1"），https://github.com/nodejs/docker-node/blob/main/docs/BestPractices.md
6. Kubernetes — Debug Running Pods > ephemeral debug container，https://kubernetes.io/docs/tasks/debug/debug-application/debug-running-pod/
7. Kubernetes — Images（避免在正式環境使用 `:latest`、沒寫 tag 時的預設值、digest），https://kubernetes.io/docs/concepts/containers/images/
8. exec — POSIX exec(1p)（"it shall replace the shell with command without creating a new process"），https://man7.org/linux/man-pages/man1/exec.1p.html ；是內建指令：本機 Bash 5.2 `type exec` 輸出 `exec is a shell builtin`
