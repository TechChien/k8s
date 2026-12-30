# Day 6 — Dockerfile：把 app 做成 image

日期：2026-12-29
路線圖：[[00-k8s-roadmap]] ｜ 對應錯題：C2（[[2026-12-21-day1-phase0-correction]]）、Day 2 Q6（[[2026-12-27-day2-correction]]） ｜ 做完接著寫：[[2026-12-29-phase0-retest]]

**今天的目標**：做出 `hello:v1` 這個 image。之後整個課程都用它部署。這是 Phase 0 的最後一天。

**做法**：先把預測填在 `＿＿`，再執行、對照。全程在 **`lab`** 裡（`multipass shell lab`）。

> [!note] 為什麼在 `lab` 裡用 Docker
> 這台 Windows 沒有安裝 Docker Desktop（路線圖原本寫錯了），所以裝在 `lab`。三台 K8s node 不裝 Docker，Phase 1 會裝 containerd。
> 做這份教材時 `cp1`、`w1`、`w2` 用不到，可以先在 Windows 執行 `multipass stop cp1 w1 w2` 省記憶體。

---

## 準備

```bash
sudo apt-get update && sudo apt-get install -y docker.io docker-buildx
sudo usermod -aG docker ubuntu        # 讓 ubuntu 不用 sudo 就能用 docker
exit                                  # 要重新登入才會生效
```
重新 `multipass shell lab`，然後確認：
```bash
docker version --format '{{.Server.Version}}'
```
⚠️ 加入 `docker` 群組等於給了 root 權限 [1]。練習用的 VM 可以，正式的機器要謹慎。

建立 app（Go 寫的小型 web server，不需要會 Go，看懂註解就好）：
```bash
mkdir -p ~/hello && cd ~/hello
cat > go.mod <<'EOT'
module hello

go 1.27
EOT
cat > main.go <<'EOT'
package main

import (
	"context"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"
)

var version = "v1"

func main() {
	greeting := os.Getenv("GREETING") // 之後用 ConfigMap 設定
	if greeting == "" {
		greeting = "hello"
	}
	host, _ := os.Hostname() // 在 K8s 裡就是 Pod 名稱

	mux := http.NewServeMux()
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprintf(w, "%s from %s (%s)\n", greeting, host, version)
	})
	mux.HandleFunc("/healthz", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprintln(w, "ok") // 之後給 probe 用
	})
	srv := &http.Server{Addr: ":8080", Handler: mux}

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGTERM, os.Interrupt)
	defer stop()
	go func() {
		log.Printf("listening on :8080 pid=%d uid=%d", os.Getpid(), os.Getuid())
		if err := srv.ListenAndServe(); err != http.ErrServerClosed {
			log.Fatal(err)
		}
	}()

	<-ctx.Done() // 等 SIGTERM
	log.Print("SIGTERM received, finishing requests")
	c, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	srv.Shutdown(c)
	log.Print("bye")
}
EOT
```

| 功能 | 之後用在哪裡 |
|---|---|
| `GREETING` 環境變數 | ConfigMap |
| 回應裡有 hostname | 看出是哪個 Pod 回應的 |
| `/healthz` | liveness / readiness probe |
| 收到 SIGTERM 先處理完請求再結束 | graceful shutdown、rolling update |

---

## 實驗 1：先做一個能動、但不好的 image

```bash
cat > Dockerfile.single <<'EOT'
FROM golang:1.27
WORKDIR /src
COPY . .
RUN CGO_ENABLED=0 go build -o /app .
ENTRYPOINT ["/app"]
EOT
docker build -f Dockerfile.single -t hello:single .      # 第一次要下載 Go image，實測約 5 分鐘
docker images hello
docker run -d --name h1 -p 8080:8080 hello:single
curl localhost:8080
docker logs h1
```

再證明 container 就是 host 上的程序（Day 2）：
```bash
pgrep -ax app                                    # 在 lab 看
docker inspect -f '{{.State.Pid}}' h1
```
**預測**：
1. image 大約多大？（app 本身只有幾 MB） 1G
2. 在 `lab` 執行 `pgrep` 看得到 container 裡的 `/app` 嗎？兩邊的 PID 一樣嗎？看的到，不一樣，一個是host上的PID，container裡面的PID是1(第一個程序)

> [!success]- 實測結果
> 1. `DISK USAGE` 是 **1.43GB**，因為整套 Go 工具都在裡面
> 2. **看得到**，但 PID 不同：`lab` 看到的是 `6848`，container 裡的 log 顯示 `pid=1`。同一個程序，因為 PID namespace 而有兩個號碼。`docker inspect` 給的是 host 上的 PID
>
> log 裡的 `uid=0` 表示它用 **root** 執行，這也是問題

---

## 實驗 2：自己寫 multi-stage Dockerfile

需求：
1. build stage 用 `golang:1.27`，取名 `builder`，工作目錄 `/src`
2. **先**複製 `go.mod`，執行 `go mod download`，**再**複製 `*.go`
3. build 指令和實驗 1 相同
4. runtime stage 用 `gcr.io/distroless/static-debian13:nonroot`
5. 只從 `builder` 拿 `/app`（**Day 1 漏掉的就是這一行**）
6. 標明 port 8080；`ENTRYPOINT` 用 exec form

```Dockerfile
FROM golang:1.27 AS builder
WORKDIR /src
COPY go.mod .
RUN go mod download
COPY *.go .
RUN CGO_ENABLED=0 go build -o /app .

FROM gcr.io/distroless/static-debian13:nonroot
COPY --from=builder /app /app
ENTRYPOINT ["/app"]
```


存成 `~/hello/Dockerfile`，然後：
```bash
docker build -t hello:v1 .
docker images hello
docker rm -f h1
docker run -d --name h2 -p 8080:8080 -e GREETING=hi hello:v1
curl localhost:8080; curl localhost:8080/healthz
docker logs h2                                   # 看 uid
docker exec h2 sh                                # 進去看看？
```
**預測**：
1. `hello:v1` 大約多大？ 1G
2. `docker exec h2 sh` 會成功嗎？ 不會，distroless版本沒有提供 shell

> [!success]- 參考解答（做完再看）
> ```dockerfile
> # ---- build stage ----
> FROM golang:1.27 AS builder
> WORKDIR /src
> COPY go.mod ./
> RUN go mod download
> COPY *.go ./
> RUN CGO_ENABLED=0 go build -o /app .
>
> # ---- runtime stage ----
> FROM gcr.io/distroless/static-debian13:nonroot
> COPY --from=builder /app /app
> EXPOSE 8080
> ENTRYPOINT ["/app"]
> ```

> [!success]- 實測結果
> 1. **20.3MB**，約是 `hello:single` 的 1/70
> 2. **失敗**：`exec: "sh": executable file not found`。distroless 裡沒有 shell [7]
>
> log 顯示 `uid=65532`：`nonroot` 這個 tag 不用 root 執行。

- **為什麼用 multi-stage**：只把需要的產物複製到最終 image，build 工具都留在前一個 stage [2]。image 更小，下載更快，可能有漏洞的東西也更少 [3]。
- **`CGO_ENABLED=0`**：產生靜態連結的執行檔，這樣才能在幾乎是空的 image 裡執行。
- **`EXPOSE` 不會真的開放 port**，只是給人看的說明 [4]。真正開放的是 `-p`。

---

## 實驗 3：cache —— 為什麼要分兩次 COPY

```bash
docker build -t hello:v1 .                       # 什麼都沒改
sed -i 's/"v1"/"v2"/' main.go
docker build -t hello:v2 .                       # 只改了 main.go
```
**預測**：改了 `main.go` 後，哪些步驟會顯示 `CACHED`，哪些會重做？
1. `COPY go.mod` no　2. `RUN go mod download` no 3. `COPY *.go` yes　4. `RUN go build` yes

> [!success]- 實測結果
> - 沒改：全部 `CACHED`
> - 改了 `main.go`：`COPY go.mod`、`go mod download` 是 `CACHED`；`COPY *.go` 和 `go build` 重做（build 花了 20 秒）
>
> 規則：某一層改變了，**後面的每一層都要重做** [5]。所以**不常改的放前面，常改的放後面**。

---

## 實驗 4：SIGTERM —— 你的 Pod 刪除要等多久

`hello:v1` 是 exec form，`/app` 就是 PID 1。另外做一個用 shell script 啟動的版本：
```bash
cat > Dockerfile.wrap <<'EOT'
FROM hello:single
RUN printf '#!/bin/sh\necho starting\n/app\n' > /start.sh && chmod +x /start.sh
ENTRYPOINT ["/start.sh"]
EOT
docker build -f Dockerfile.wrap -t hello:wrap .
docker run -d --name h3 hello:wrap

time docker stop h2                              # A：exec form
docker logs h2
time docker stop h3                              # B：shell script
docker logs h3
docker inspect -f '{{.Name}} exit={{.State.ExitCode}}' h2 h3
```
**預測**：
1. A、B 各要多久？ instant, 10s
2. A、B 的 exit code 各是多少？ 0, 137

> [!success]- 實測結果
> | | 時間 | exit code | log 最後一行 |
> |---|---|---|---|
> | A：exec form | **1.3 秒** | **0** | `bye`（有收尾） |
> | B：shell script | **11.2 秒** | **137** | `listening ...`（沒有收尾） |
>
> B 的 PID 1 是 shell，它不會把 SIGTERM 轉給 `/app`（log 顯示 `pid=7`）。Docker 等到逾時，就用 SIGKILL 強制結束 [8]。K8s 預設等 30 秒，所以就是 Day 2 Q6 的「刪 Pod 要等 30 秒」。
>
> 只要把 `start.sh` 的最後一行改成 `exec /app` 就會修好（實測 1.4 秒，log 有 `bye`）：`exec` 讓 `/app` **取代** shell，成為 PID 1。
> 寫成 shell form（`ENTRYPOINT /app`）也有同樣的問題：它透過 `/bin/sh -c` 啟動，**不會傳遞 signal** [4]，實測等了 12.6 秒。所以一律用 exec form。

---

## 實驗 5：OOM 的證據

```bash
docker run --name oom --memory 50m python:3.13-alpine python -c "b=bytearray(200*1024*1024)"
echo "exit=$?"
docker inspect -f 'OOMKilled={{.State.OOMKilled}} exit={{.State.ExitCode}}' oom h3
sudo journalctl -k | grep -i 'Memory cgroup out of memory' | tail -1
```
**預測**：`oom` 和 `h3` 的 exit code 會不會一樣？`OOMKilled` 會不會一樣？ 一樣(exit code:137), 不一樣，oom OOMKilled: true, h3 OOMKilled: false

> [!success]- 實測結果
> | | exit code | `OOMKilled` |
> |---|---|---|
> | `oom` | 137 | **true** |
> | `h3`（實驗 4 逾時被結束） | 137 | **false** |
>
> kernel log：`Memory cgroup out of memory: Killed process 11695 (python)`
>
> 兩個都是被 SIGKILL 結束，所以**只看 137 分不出原因**，要看 `OOMKilled`（K8s 是 `Reason`）和 kernel log。

---

## 實驗 6：推到 Docker Hub

需要一個 [Docker Hub](https://hub.docker.com/) 帳號。⚠️ 免費的公開 repository **任何人都能下載**，不要把密碼或金鑰放進 image。這一段需要你的帳號，**教材沒有實測**。
```bash
docker login -u <你的帳號>                        # 密碼請用 Personal Access Token
docker tag hello:v1 <你的帳號>/hello:v1
docker push <你的帳號>/hello:v1
```
- 完整名稱是 `<registry>/<帳號>/<名稱>:<tag>`，沒寫 registry 就是 Docker Hub，沒寫 tag 就是 `latest`。
- **不要用 `latest`**：很難知道正在執行哪一版，也很難 rollback [6]。
- 不想註冊也可以先跳過，Phase 1 可以改用 `docker save` 把 image 匯入 node。

## 清理

```bash
docker rm -f h1 h2 h3 oom 2>/dev/null
docker images                                     # 留下 hello:v1、hello:v2
sed -i 's/"v2"/"v1"/' ~/hello/main.go
```
`lab` 的磁碟只有 10G，golang image 很大。空間不夠時用 `docker image prune` 和 `docker builder prune`。

---

## 重點整理

1. **`COPY --from=<stage>`** 是 multi-stage 的關鍵。**目的**是最終 image 只留執行需要的東西。
2. 不常改的步驟放前面，cache 才有用。
3. `ENTRYPOINT` 用 exec form；一定要用 script 啟動時，最後一行用 `exec`。
4. 不要用 root 執行，不要用 `latest`。
5. 137 = 被 SIGKILL。是不是 OOM，要看 `OOMKilled`。

---

## 驗收題（不看上面；每一小題都要回答，寫指令的題目先執行過再交）

1. 貼上你的 `Dockerfile`。
   (a) 用 multi-stage 的**目的**是什麼？把 build相關的留在build stage,可以縮小runtime image版本。
   (b) 刪掉 `COPY --from=builder` 那行，build 會成功嗎？執行時會怎樣？ 不會，因為沒有編譯後的檔案

2. 下面的 Node.js Dockerfile，每次改一行程式都要重裝套件。
   ```dockerfile
   FROM node:22
   WORKDIR /app
   COPY ./package.json .
   RUN npm ci
   COPY . .
   CMD ['exec','npm','start']
   ```
   (a) 為什麼？ 因為`COPY . .` 在`npm ci`之前表示有檔案改變，`COPY . .`後cache失效重作。
   (b) 改正它（順便修正 signal 的問題）。

3. 你的 Pod 刪除時總是等滿 30 秒，`ENTRYPOINT` 是 `["/start.sh"]`。
   (a) 原因是什麼？因為 shell PID =1 不會把 signal傳給 app
   (b) 改哪一行？改 ENTRYPOINT `["exec /start.sh"]`
   (c) 等滿之後，container 的 exit code 會是多少？ 137

4. 同事想 `kubectl exec` 進 distroless 的 container 除錯，結果失敗。
   (a) 為什麼？因為 distroless 沒有shell
   (b) 為什麼正式環境還是值得用它？因為安裝套件少，減少曝顯漏洞相對少

5. 正式環境部署 `myapp:latest`。
   (a) 有什麼問題？有，latest是動態指標，會指向最新版本。
   (b) 應該怎麼寫？固定版本

---

## References

1. Docker — Linux post-installation steps（docker 群組的權限），https://docs.docker.com/engine/install/linux-postinstall/
2. Docker — Multi-stage builds（"You can selectively copy artifacts from one stage to another, leaving behind everything you don't want in the final image"），https://docs.docker.com/build/building/multi-stage/
3. Docker — Building best practices（"shrinks the size of your image and minimizes the number of vulnerabilities introduced through the dependencies"），https://docs.docker.com/build/building/best-practices/
4. Docker — Dockerfile reference（`EXPOSE`："doesn't actually publish the port"；`ENTRYPOINT` shell form："does not pass signals"），https://docs.docker.com/reference/dockerfile/
5. Docker — Build cache（"Once a layer changes, then all downstream layers need to be rebuilt as well"），https://docs.docker.com/build/cache/
6. Kubernetes — Images（"You should avoid using the :latest tag when deploying containers in production"），https://kubernetes.io/docs/concepts/containers/images/
7. Distroless（不含 shell；`nonroot` tag），https://github.com/GoogleContainerTools/distroless
8. Docker — docker container stop（先送 SIGTERM，逾時後送 SIGKILL），https://docs.docker.com/reference/cli/docker/container/stop/
9. 本機實測 2026-12-29：臨時 VM（Ubuntu 24.04、2C/2G/10G，和 `lab` 相同規格），Docker 29.1.3、buildx 0.30.1。實驗 6 未實測
